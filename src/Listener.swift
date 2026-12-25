import Network
import Foundation

// One bounded HTTP request per loopback connection. No command output leaves the app.
final class Listener {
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
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 5) { connection.cancel() }
            Self.receive(connection, Data(), config, accept)
        }
        listener.start(queue: queue)
    }

    static func receive(_ conn: NWConnection, _ previous: Data, _ config: Config, _ accept: @escaping (Request) -> Bool) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { bytes, _, _, _ in
            guard let bytes, !bytes.isEmpty, previous.count + bytes.count <= 8192 else { return conn.cancel() }
            let data = previous + bytes
            let more = { receive(conn, data, config, accept) }
            guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { return more() }
            let lines = String(decoding: data[..<split.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String:String] = [:]
            for line in lines.dropFirst() {
                let parts = line.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, headers[parts[0].lowercased()] == nil else { return conn.cancel() }
                headers[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
            }
            guard headers["host"] == "127.0.0.1:49583", headers["transfer-encoding"] == nil,
                  let origin = headers["origin"],
                  config.allowedOrigins.contains(origin) else { return conn.cancel() }
            let status: String
            if lines.first == "OPTIONS /approve HTTP/1.1" {
                status = "204 No Content"
            } else {
                guard lines.first == "POST /approve HTTP/1.1", headers["x-t3-approve"] == "1",
                      let length = Int(headers["content-length"] ?? ""), (1...360).contains(length) else { return conn.cancel() }
                let body = data[split.upperBound...]
                if body.count < length { return more() }
                guard body.count == length, let request = Request(String(decoding: body, as: UTF8.self), config: config) else { return conn.cancel() }
                status = accept(request) ? "202 Accepted" : "409 Conflict"
            }
            let reply = ["HTTP/1.1 " + status, "Access-Control-Allow-Origin: " + origin,
                "Access-Control-Allow-Private-Network: true", "Access-Control-Allow-Headers: X-T3-Approve, Content-Type",
                "Access-Control-Allow-Methods: POST, OPTIONS", "Connection: close", "Content-Length: 0", "", ""]
            conn.send(content: Data(reply.joined(separator: "\r\n").utf8), completion: .contentProcessed { _ in conn.cancel() })
        }
    }
}
