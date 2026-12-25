import CryptoKit
import Foundation

let example = try String(contentsOfFile: "config.example.json", encoding: .utf8)
func load(_ text: String) throws -> Config { try Config(data: Data(text.utf8)) }
let config = try load(example)
precondition(config.defaultTarget.id == "mini" && config.allowedOrigins.count == 3)
precondition(config.targets[1].identityPath == NSHomeDirectory() + "/.ssh/id_ed25519")
for (original, replacement) in [
    ("true", "false"), ("true", "1"), ("\"studio\"", "\"mini\""),
    ("\"studio\"", "\"../oops\""), ("\"studio\"", "\"Mini\""),
    ("\"studio\"", "\"studio\", \"default\":true"),
    ("Mac Studio", "Mac Mini"), ("Mac Studio", "Mac\\nStudio"),
    ("alice@", "-oProxyCommand@"), ("alice@", "alice@host "),
    ("alice@", ""), ("~/.ssh/id_ed25519", "relative"),
    ("t3code://app", "*"), ("t3code://app", "null"), ("t3code://app", "http://example.org"),
    ("t3code://app", "https://example.org/path"), ("t3code://app", "https://example.org:65536"),
    ("t3code://app", "https://example.org\\r\\nFoo: bar")
] {
    let invalid = example.replacingOccurrences(of: original, with: replacement)
    precondition(invalid != example && (try? load(invalid)) == nil, replacement)
}
let custom = try load(example.replacingOccurrences(of: "\"mini\"", with: "\"lab\"")
    .replacingOccurrences(of: "t3code://app", with: "https://example.org:8443")
    .replacingOccurrences(of: "~/.ssh/id_ed25519", with: "/tmp/test-key"))
precondition(Request("sudo id", config: custom)?.target.id == "lab")
precondition(custom.defaultTarget.identityPath == "/tmp/test-key")
precondition(Request("ssh mini sudo id", config: custom) == nil)

func parse(_ value: String) -> Request? { Request(value, config: config) }
let limit = "sudo ls " + String(repeating: "x", count: 352)
for (value, id, command) in [
    ("sudo id -u", "mini", "/usr/bin/id -u"),
    ("sudo id  -u", "mini", "/usr/bin/id -u"),
    ("ssh -t studio 'sudo /opt/tools/test -v'", "studio", "/opt/tools/test -v"),
    ("ssh mini sudo launchctl list", "mini", "/bin/launchctl list"),
    ("ssh -tt studio \"sudo /bin/ls /tmp\"", "studio", "/bin/ls /tmp")
] {
    let request = parse(value)
    precondition(request?.target.id == id && request?.command == command, value)
}
let flagged = parse("sudo /bin/ls --flag=value /tmp")
precondition(flagged?.command == "/bin/ls --flag=value /tmp")
precondition(flagged?.shellCommand == "'/bin/ls' '--flag=value' '/tmp'")
precondition(parse(limit) != nil)
for value in ["sudo /bin/ls =id", "sudo /", "", limit + "x", "ssh other sudo id", "ssh -tt -t mini sudo id",
    "sudo  id", "sudo id ", "ssh studio 'sudo  id'", "ssh studio 'sudo id '",
    "sudo -S id", "sudo -- id", "sudo -u root id", "sudo id;whoami", "sudo id\n",
    "sudo id | cat", "sudo id $(echo hi)", "sudo id \u{202e}", "sudo ~/foo",
    "sudo id >foo", "ssh -t mini 'sudo id\"", "sudo id <file", "sudo ls *",
    "sudo ./id", "sudo ../id", "sudo id && pwd", "sudo id $HOME", "sudo id #",
    "sudo id \u{0}", "sudo id\t-u", "sudo id 'x'", "sudo id \\x"] {
    precondition(parse(value) == nil, value)
}
print("Config and request tests passed")

let secret = try P256.KeyAgreement.PrivateKey().sharedSecretFromKeyAgreement(with: P256.KeyAgreement.PrivateKey().publicKey)
let target = config.defaultTarget
let alias = Target(id: "alias", name: "Alias", login: target.login, identityFile: nil, default: nil)
let moved = Target(id: target.id, name: target.name, login: "alice@other.local", identityFile: nil, default: nil)
let key = Vault.derive(secret, target)
precondition(key == Vault.derive(secret, target))
precondition(key != Vault.derive(secret, alias))
precondition(key != Vault.derive(secret, moved))
print("Vault binding tests passed")

let marker = Data("T3-prompt".utf8)
for split in 0..<marker.count {
    var buffer = marker.prefix(split)
    precondition(Prompt.consume(marker, from: &buffer) == .pending)
    buffer.append(marker.dropFirst(split))
    buffer.append(Data("trailing".utf8))
    precondition(Prompt.consume(marker, from: &buffer) == .matched && buffer == Data("trailing".utf8))
}
var exact = marker
precondition(Prompt.consume(marker, from: &exact) == .matched && exact.isEmpty)
for invalid in ["banner\nT3-prompt", "T3-wrong", " T3-prompt"] {
    var buffer = Data(invalid.utf8)
    precondition(Prompt.consume(marker, from: &buffer) == .rejected && buffer == Data(invalid.utf8))
}
print("Prompt framing tests passed")

func testSupervisor(_ command: [String], cancel: Bool, status: Int32) throws {
    let session = RunSession(), process = session.ssh, output = Pipe()
    let token = "STOP-" + UUID().uuidString
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", supervisor(token: token), "_"] + command
    process.standardOutput = output
    process.standardError = output
    try process.run()
    defer { session.closeInput() }
    // Each cancellable fixture reports its own PID immediately before exec.
    var pid: pid_t?
    if cancel {
        var dummy = Data("test".utf8)
        session.send(&dummy)
        precondition(dummy == Data(repeating: 0, count: 4))
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        guard let child = pid_t(line.trimmingCharacters(in: .newlines)), child > 1, kill(child, 0) == 0 else {
            preconditionFailure("Expected a live sleep process, got \(line)")
        }
        pid = child
    }
    let deadline = DispatchTime.now() + 2
    if cancel {
        session.cancel()
        session.cancel()
    }
    while process.isRunning && DispatchTime.now() < deadline { Thread.sleep(forTimeInterval: 0.01) }
    guard !process.isRunning else {
        session.closeInput()
        process.terminate()
        preconditionFailure("Supervisor timed out: \(command)")
    }
    process.waitUntilExit()
    if let pid {
        precondition(kill(pid, 0) == -1 && errno == ESRCH, "Surviving child \(pid)")
        precondition(session.outcome(confirmed: true) == .cancelled)
        precondition(session.outcome(confirmed: false) == .unconfirmed)
    } else {
        precondition(session.outcome(confirmed: true) == .exit(status))
    }
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    precondition(text.contains(token) && process.terminationStatus == status, "\(process.terminationStatus) \(text)")
    precondition(DispatchTime.now() < deadline, "Supervisor did not release its output promptly")
}
try testSupervisor(["/usr/bin/true"], cancel: false, status: 0)
try testSupervisor(["/bin/sh", "-c", "exit 7"], cancel: false, status: 7)
try testSupervisor(["/bin/sh", "-c", "echo $$; exec /bin/sleep 30"], cancel: true, status: 143)
try testSupervisor(["/bin/sh", "-c", "trap '' TERM; echo $$; exec /bin/sleep 30"], cancel: true, status: 137)
try testSupervisor(["/bin/sh", "-c", "/bin/sh -c 'trap \"\" TERM; echo $$; exec /bin/sleep 30' & wait"],
                   cancel: true, status: 143)
print("Supervisor completion and cancellation tests passed")
