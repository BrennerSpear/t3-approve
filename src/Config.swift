import Foundation

struct Target: Decodable {
    let id, name, login: String
    let identityFile: String?
    let `default`: Bool?

    var identityPath: String {
        ((identityFile ?? "~/.ssh/id_ed25519") as NSString).expandingTildeInPath
    }
}

struct Config {
    let targets: [Target]
    let defaultTarget: Target
    let allowedOrigins: Set<String>

    private struct Settings: Decodable {
        let targets: [Target]
        let allowedOrigins: [String]
    }

    static func bundled() throws -> Config {
        guard let url = Bundle.main.url(forResource: "config", withExtension: "json") else {
            throw Failure("Missing bundled config.json.")
        }
        return try Config(data: Data(contentsOf: url))
    }

    init(data: Data) throws {
        let settings = try JSONDecoder().decode(Settings.self, from: data)
        targets = settings.targets
        let defaults = targets.filter { $0.default == true }
        guard defaults.count == 1, let first = defaults.first,
              Set(targets.map(\.id)).count == targets.count,
              Set(targets.map(\.name)).count == targets.count else {
            throw Failure("Use unique target IDs and names and exactly one default.")
        }
        defaultTarget = first
        for target in targets {
            guard target.id.matches(#"[a-z][a-z0-9_-]{0,39}"#),
                  target.name.matches(#"[A-Za-z0-9][A-Za-z0-9 ._-]{0,49}"#),
                  target.login.matches(#"[A-Za-z0-9_][A-Za-z0-9_.-]*@[A-Za-z0-9][A-Za-z0-9.-]*"#),
                  (target.identityFile ?? "~/.ssh/id_ed25519").matches(#"~?/[a-zA-Z0-9_./ -]+"#)
            else { throw Failure("Invalid target ID, name, user@host or SSH key path.") }
        }
        allowedOrigins = Set(settings.allowedOrigins)
        guard !allowedOrigins.isEmpty, allowedOrigins.allSatisfy({ origin in
            if origin == "t3code://app" { return true }
            guard origin.matches(#"(?:https://[a-z0-9][a-z0-9.-]*|http://(?:localhost|127\.0\.0\.1))(?::[0-9]{1,5})?"#),
                  let parts = URLComponents(string: origin) else { return false }
            return (1...65535).contains(parts.port ?? 443)
        }) else { throw Failure("Use exact T3 app, HTTPS or loopback HTTP origins.") }
    }
}

private extension String {
    func matches(_ pattern: String) -> Bool {
        range(of: #"\A(?:"# + pattern + #")\z"#, options: .regularExpression) != nil
    }
}

struct Failure: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
