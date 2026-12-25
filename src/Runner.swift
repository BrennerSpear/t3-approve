import Foundation

func run(_ request: Request, launch: (Process) throws -> Void,
         unlock: (Target) throws -> Data = Vault.unlock) throws -> (status: Int32, text: String) {
    let ssh = Process(), input = Pipe(), output = Pipe()
    let marker = "T3-" + UUID().uuidString
    guard let hosts = Bundle.main.path(forResource: "known_hosts", ofType: nil) else { throw Failure("Missing host keys.") }
    ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    ssh.arguments = ["-F", "/dev/null", "-T", "-oBatchMode=yes", "-oIdentitiesOnly=yes", "-oIdentityAgent=none",
        "-oConnectTimeout=10", "-oServerAliveInterval=15", "-oServerAliveCountMax=2",
        "-oStrictHostKeyChecking=yes", "-oGlobalKnownHostsFile=/dev/null", "-oUserKnownHostsFile=\"\(hosts)\"",
        "-i", request.target.identityPath, request.target.login,
        "exec /usr/bin/sudo -kS -p \(marker) -- \(request.shellCommand)"]
    ssh.standardInput = input
    ssh.standardOutput = output
    ssh.standardError = output
    var password = try unlock(request.target)
    defer { password.resetBytes(in: 0..<password.count) }
    try launch(ssh)
    defer {
        try? input.fileHandleForWriting.close()
        if ssh.isRunning { ssh.terminate() }
    }
    var buffer = Data(), awaitingPrompt = true, truncated = false
    let expected = Data(marker.utf8)
    while true {
        let chunk = output.fileHandleForReading.availableData
        if chunk.isEmpty { break }
        buffer.append(chunk)
        // Refuse to send a password after banners or unexpected output.
        if awaitingPrompt && !expected.starts(with: buffer) {
            awaitingPrompt = false
            password.resetBytes(in: 0..<password.count)
            try input.fileHandleForWriting.close()
        }
        if awaitingPrompt && buffer == expected {
            awaitingPrompt = false
            buffer.removeAll()
            try input.fileHandleForWriting.write(contentsOf: password)
            password.resetBytes(in: 0..<password.count)
            try input.fileHandleForWriting.write(contentsOf: Data([10]))
            try input.fileHandleForWriting.close()
        }
        if buffer.count > 16384 {
            truncated = true
            buffer = Data(buffer.suffix(16384))
        }
    }
    ssh.waitUntilExit()
    let result = String(decoding: buffer, as: UTF8.self).replacingOccurrences(of: marker, with: "")
    let notice = truncated ? "[Output truncated to last 16 KB]\n" : ""
    return (ssh.terminationStatus, "Exit \(ssh.terminationStatus)\n" + notice + result)
}
