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
    "sudo -S id", "sudo -- id", "sudo -u root id", "sudo id;whoami", "sudo id\n",
    "sudo id | cat", "sudo id $(echo hi)", "sudo id \u{202e}", "sudo ~/foo",
    "sudo id >foo", "ssh -t mini 'sudo id\"", "sudo id <file", "sudo ls *",
    "sudo ./id", "sudo ../id", "sudo id && pwd", "sudo id $HOME", "sudo id #",
    "sudo id \u{0}", "sudo id\t-u", "sudo id 'x'", "sudo id \\x"] {
    precondition(parse(value) == nil, value)
}
print("Config and request tests passed")
