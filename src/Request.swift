import Foundation

struct Request {
    let target: Target
    let command: String

    // Validation excludes single quotes. Quote every word to suppress shell expansion.
    var shellCommand: String {
        command.split(separator: " ").map { "'" + $0 + "'" }.joined(separator: " ")
    }

    // Treat the renderer as untrusted. No shell expansion, sudo flags or relative executables.
    init?(_ input: String, config: Config) {
        guard input.utf8.count <= 360, input.utf8.allSatisfy({ (32...126).contains($0) }) else { return nil }
        var text = input[...]
        var host = config.defaultTarget
        if text.hasPrefix("ssh ") {
            text = text.dropFirst(4)
            if let flag = ["-tt ", "-t "].first(where: { text.hasPrefix($0) }) { text = text.dropFirst(flag.count) }
            guard let space = text.firstIndex(of: " "), let remote = config.targets.first(where: { $0.id == text[..<space] }) else { return nil }
            host = remote
            text = text[text.index(after: space)...]
            if let quote = text.first, quote == "'" || quote == "\"" {
                guard text.count > 1, text.last == quote else { return nil }
                text = text.dropFirst().dropLast()
            }
        }
        guard text.hasPrefix("sudo ") else { return nil }
        text = text.dropFirst(5)
        guard text.first != " ", text.last != " " else { return nil }
        var words = text.split(separator: " ").map(String.init)
        guard let tool = words.first, tool.count > 1, words.allSatisfy({ word in
            !word.hasPrefix("=") && word.range(of: "^[A-Za-z0-9_./:@%+=,-]+$", options: .regularExpression) != nil
        }) else { return nil }
        if !tool.hasPrefix("/") {
            let tools = ["id":"/usr/bin/id", "whoami":"/usr/bin/whoami", "ls":"/bin/ls",
                         "launchctl":"/bin/launchctl", "pmset":"/usr/bin/pmset", "defaults":"/usr/bin/defaults",
                         "softwareupdate":"/usr/sbin/softwareupdate", "systemsetup":"/usr/sbin/systemsetup"]
            guard let path = tools[tool] else { return nil }
            words[0] = path
        }
        target = host
        command = words.joined(separator: " ")
    }
}
