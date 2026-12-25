import Foundation

// Preserve stdin explicitly: a non-interactive shell can give background jobs /dev/null.
// After EOF, finish escalation even if the main command exits before its children.
func supervisor(token: String) -> String {
    """
    exec 3<&0
    "$@" </dev/null 3<&- & pid=$!
    (
        while IFS= read -r _; do :; done
        trap "" TERM
        children=$(/usr/bin/pgrep -P "$pid")
        /usr/bin/pkill -TERM -P "$pid" 2>/dev/null
        kill -TERM "$pid" 2>/dev/null
        for i in 1 2 3 4 5 6 7 8 9 10; do
            kill -0 "$pid" $children 2>/dev/null || exit 0
            /bin/sleep 0.1
        done
        /usr/bin/pkill -KILL -P "$pid" 2>/dev/null
        kill -KILL "$pid" $children 2>/dev/null
        for i in 1 2 3; do
            /bin/sleep 0.1
            kill -0 "$pid" $children 2>/dev/null || exit 0
        done
        exit 1
    ) <&3 3<&- & watch=$!
    exec 3<&-
    wait "$pid" 2>/dev/null
    st=$?
    kill "$watch" 2>/dev/null
    wait "$watch" 2>/dev/null
    case $? in
        0|143) printf %s \(token) >&2 ;;
    esac
    exit "$st"
    """
}

enum Prompt {
    case pending, matched, rejected

    static func consume(_ expected: Data, from buffer: inout Data) -> Prompt {
        if buffer.starts(with: expected) {
            buffer.removeFirst(expected.count)
            return .matched
        }
        return expected.starts(with: buffer) ? .pending : .rejected
    }
}

enum Outcome: Equatable {
    case exit(Int32), cancelled, unconfirmed

    var title: String {
        switch self {
        case .exit(let status): return "Exit \(status)"
        case .cancelled: return "Cancelled (remote command stopped)"
        case .unconfirmed: return "Cancelled (SSH disconnected; remote stop unconfirmed)"
        }
    }
}

// Serialize stdin writes on the worker with Cancel and Quit on the main thread.
final class RunSession {
    let ssh = Process()
    private let input = Pipe()
    private let lock = NSLock()
    private var cancelled = false
    private var forced = false

    init() { ssh.standardInput = input }

    func send(_ password: inout Data) {
        lock.lock()
        defer { lock.unlock() }
        defer { password.resetBytes(in: 0..<password.count) }
        guard !cancelled else { return }
        do {
            try input.fileHandleForWriting.write(contentsOf: password)
            try input.fileHandleForWriting.write(contentsOf: Data([10]))
        } catch {
            try? input.fileHandleForWriting.close()
        }
    }

    func closeInput() {
        lock.lock()
        defer { lock.unlock() }
        try? input.fileHandleForWriting.close()
    }

    func cancel() {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled, ssh.isRunning else { return }
        cancelled = true
        try? input.fileHandleForWriting.close()
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            defer { self.lock.unlock() }
            if self.ssh.isRunning {
                self.forced = true
                self.ssh.terminate()
            }
        }
    }

    func outcome(confirmed: Bool) -> Outcome {
        lock.lock()
        defer { lock.unlock() }
        guard cancelled else { return .exit(ssh.terminationStatus) }
        return confirmed && !forced ? .cancelled : .unconfirmed
    }
}

func run(_ request: Request, launch: (RunSession) throws -> Void,
         unlock: (Target) throws -> Data = Vault.unlock) throws -> (outcome: Outcome, text: String) {
    let session = RunSession(), output = Pipe()
    let ssh = session.ssh
    let marker = "T3-" + UUID().uuidString, token = "STOP-" + UUID().uuidString
    guard let hosts = Bundle.main.path(forResource: "known_hosts", ofType: nil) else { throw Failure("Missing host keys.") }
    ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    ssh.arguments = ["-F", "/dev/null", "-T", "-oBatchMode=yes", "-oIdentitiesOnly=yes", "-oIdentityAgent=none",
        "-oConnectTimeout=10", "-oServerAliveInterval=15", "-oServerAliveCountMax=2",
        "-oHostKeyAlgorithms=ssh-ed25519", "-oUpdateHostKeys=no",
        "-oStrictHostKeyChecking=yes", "-oGlobalKnownHostsFile=/dev/null", "-oUserKnownHostsFile=\"\(hosts)\"",
        "-i", request.target.identityPath, request.target.login,
        "exec /usr/bin/sudo -kS -p \(marker) -- /bin/sh -c '\(supervisor(token: token))' _ \(request.shellCommand)"]
    ssh.standardOutput = output
    ssh.standardError = output
    var password = try unlock(request.target)
    defer { password.resetBytes(in: 0..<password.count) }
    try launch(session)
    defer { session.closeInput() }
    var buffer = Data(), awaitingPrompt = true, confirmed = false, truncated = false
    let expected = Data(marker.utf8), confirmation = Data(token.utf8)
    while true {
        let chunk = output.fileHandleForReading.availableData
        if chunk.isEmpty { break }
        buffer.append(chunk)
        if awaitingPrompt {
            switch Prompt.consume(expected, from: &buffer) {
            case .pending: continue
            case .matched: session.send(&password)
            case .rejected:
                password.resetBytes(in: 0..<password.count)
                session.closeInput()
            }
            awaitingPrompt = false
        }
        // Never leave sudo waiting for a second password after a failed attempt.
        if buffer.range(of: expected) != nil { session.closeInput() }
        // SSH can deliver stderr before the last chunk of stdout.
        if let range = buffer.range(of: confirmation) {
            confirmed = true
            buffer.removeSubrange(range)
        }
        if buffer.count > 16384 {
            truncated = true
            buffer = Data(buffer.suffix(16384))
        }
    }
    ssh.waitUntilExit()
    let outcome = session.outcome(confirmed: confirmed)
    let notice = truncated ? "[Output truncated to last 16 KB]\n" : ""
    let text = String(decoding: buffer, as: UTF8.self).replacingOccurrences(of: marker, with: "")
    return (outcome, outcome.title + "\n" + notice + text)
}
