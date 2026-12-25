import Network
import Foundation

// One bounded HTTP request per loopback connection. No command output leaves the app.
final class Listener {
    private static let maxConnections = 32
    private var active = 0
    let listener: NWListener
    init(config: Config, accept: @escaping (Request) -> Bool, onFailure: @escaping (Error) -> Void) throws {
        let queue = DispatchQueue(label: "t3approve.listener")
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 49583)
        listener = try NWListener(using: params)
        listener.stateUpdateHandler = { state in
            if case .failed(let error) = state {
                DispatchQueue.main.async { onFailure(error) }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.active < Self.maxConnections else { return connection.cancel() }
            self.active += 1
            // All callbacks run on queue. The timeout must not retain a finished connection.
            var closed = false
            var timeout: DispatchWorkItem?
            let finish = { [weak connection] in
                guard !closed else { return }
                closed = true
                timeout?.cancel()
                timeout = nil
                connection?.cancel()
                self.active -= 1
            }
            let work = DispatchWorkItem(block: finish)
            timeout = work
            queue.asyncAfter(deadline: .now() + 5, execute: work)
            connection.stateUpdateHandler = { state in
                switch state {
                case .failed, .cancelled: finish()
                default: break
                }
            }
            connection.start(queue: queue)
            Self.receive(connection, Data(), config, accept, { closed }, finish)
        }
        listener.start(queue: queue)
    }

    private static func receive(_ conn: NWConnection, _ previous: Data, _ config: Config,
                                _ accept: @escaping (Request) -> Bool, _ closed: @escaping () -> Bool,
                                _ finish: @escaping () -> Void) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { bytes, _, complete, error in
            guard !closed(), error == nil, let bytes, !bytes.isEmpty,
                  previous.count + bytes.count <= 8192 else { return finish() }
            let data = previous + bytes
            let more = {
                guard !complete else { return finish() }
                receive(conn, data, config, accept, closed, finish)
            }
            guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return more() }
            let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String:String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                guard parts.count == 2, !parts[0].isEmpty, parts[0].utf8.allSatisfy(isToken),
                      headers[parts[0].lowercased()] == nil else { return finish() }
                headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
            }
            guard headers["host"] == "127.0.0.1:49583", headers["transfer-encoding"] == nil else { return finish() }
            let allowOrigin: String
            if let origin = headers["origin"] {
                guard config.allowedOrigins.contains(origin) else { return finish() }
                allowOrigin = origin
            } else {
                // T3 Code Desktop (Electron) strips `Origin` on outbound requests from `t3code://app`.
                // Browsers always attach `Origin` on cross-origin POST and CORS preflight requests.
                guard config.allowedOrigins.contains("t3code://app") else { return finish() }
                allowOrigin = "*"
            }
            let status: String
            if lines.first == "OPTIONS /approve HTTP/1.1" {
                status = "204 No Content"
            } else {
                guard lines.first == "POST /approve HTTP/1.1", headers["x-t3-approve"] == "1",
                      let length = Int(headers["content-length"] ?? ""), (1...360).contains(length) else { return finish() }
                let body = data[split.upperBound...]
                if body.count < length { return more() }
                guard body.count == length, let request = Request(String(decoding: body, as: UTF8.self), config: config) else { return finish() }
                status = accept(request) ? "202 Accepted" : "409 Conflict"
            }
            let reply = ["HTTP/1.1 " + status, "Access-Control-Allow-Origin: " + allowOrigin,
                "Access-Control-Allow-Private-Network: true", "Access-Control-Allow-Headers: X-T3-Approve, Content-Type",
                "Access-Control-Allow-Methods: POST, OPTIONS", "Vary: Origin", "Connection: close", "Content-Length: 0", "", ""]
            conn.send(content: Data(reply.joined(separator: "\r\n").utf8), completion: .contentProcessed { _ in finish() })
        }
    }

    private static func isToken(_ byte: UInt8) -> Bool {
        switch byte {
        case 48...57, 65...90, 97...122: return true
        default: return "!#$%&'*+-.^_`|~".utf8.contains(byte)
        }
    }
}
