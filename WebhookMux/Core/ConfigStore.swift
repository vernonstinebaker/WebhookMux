import Foundation

nonisolated enum ConfigError: Error, Equatable, LocalizedError {
    case emptyHost
    case invalidPort(Int)
    case emptyRouteName
    case invalidPath(String)
    case duplicateRouteName(String)
    case invalidMethod(String)
    case emptyDestinationName(String)
    case invalidDestinationURL(String, String)
    case invalidRetries(Int)

    var errorDescription: String? {
        switch self {
        case .emptyHost: return "Listen host must not be empty."
        case .invalidPort(let port): return "Port \(port) is outside 1...65535."
        case .emptyRouteName: return "Route name must not be empty."
        case .invalidPath(let path): return "Route path '\(path)' must start with '/'."
        case .duplicateRouteName(let name): return "Duplicate route name '\(name)'."
        case .invalidMethod(let method): return "Unsupported HTTP method '\(method)'."
        case .emptyDestinationName(let route): return "Destination name in route '\(route)' must not be empty."
        case .invalidDestinationURL(let name, let url): return "Destination '\(name)' has invalid URL '\(url)'."
        case .invalidRetries(let count): return "Retries \(count) is outside 0...5."
        }
    }
}

nonisolated enum SecretAlias {
    static let pushoverToken = "pushover-token"
    static let pushoverUser = "pushover-user"
    static let grokBearer = "grok-bearer"
    static let all = [pushoverToken, pushoverUser, grokBearer]
}

/// Loads and atomically persists the JSON config. Secrets never appear here: only
/// aliases are stored.
nonisolated struct ConfigStore: Sendable {
    let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    static func applicationSupportURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("WebhookMux", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    /// Sample config: Pushover enabled, Grok Bot disabled until its alias is set.
    static func sample() -> MuxConfig {
        MuxConfig(
            listen: ListenConfig(host: "127.0.0.1", port: 8789, allowGET: false),
            routes: [
                Route(
                    name: "Ping",
                    path: "/ping",
                    methods: ["POST"],
                    destinations: [
                        Destination(
                            name: "Pushover",
                            enabled: true,
                            url: "https://api.pushover.net/1/messages.json",
                            method: "POST",
                            contentType: "application/x-www-form-urlencoded",
                            body: BodySpec(mode: .fields, fields: [
                                "token": .secret(SecretAlias.pushoverToken),
                                "user": .secret(SecretAlias.pushoverUser),
                                "message": .variable("MESSAGE"),
                                "title": .variable("NAME"),
                                "url": .variable("URL"),
                            ]),
                            headers: ["X-WebhookMux-Route": .literal("ping")],
                            retries: 2
                        ),
                        Destination(
                            name: "Grok Bot",
                            enabled: false,
                            url: "https://api.x.ai/v1/routines/webhook",
                            method: "POST",
                            contentType: "application/json",
                            body: BodySpec(mode: .fields, fields: [
                                "message": .variable("MESSAGE"),
                                "monitor": .variable("NAME"),
                                "url": .variable("URL"),
                                "status": .variable("STATUS"),
                            ]),
                            headers: ["Authorization": .secret(SecretAlias.grokBearer)],
                            retries: 2
                        ),
                    ]
                ),
            ]
        )
    }

    /// Missing file means "first run": return the sample without writing it.
    func load() throws -> MuxConfig {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return Self.sample()
        }
        let data = try Data(contentsOf: fileURL)
        let config = try JSONDecoder().decode(MuxConfig.self, from: data)
        try Self.validate(config)
        return config
    }

    /// Validate first, then write to a temp file in the same directory and rename.
    func save(_ config: MuxConfig) throws {
        try Self.validate(config)
        let data = try JSONEncoder().encode(config)
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tempURL = directory
            .appendingPathComponent("config.json.\(UUID().uuidString).tmp")
        var moved = false
        defer {
            if !moved { try? FileManager.default.removeItem(at: tempURL) }
        }
        try data.write(to: tempURL, options: [.atomic])
        _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tempURL)
        moved = true
    }

    static func validate(_ config: MuxConfig) throws {
        guard !config.listen.host.isEmpty else { throw ConfigError.emptyHost }
        guard (1...65535).contains(config.listen.port) else {
            throw ConfigError.invalidPort(config.listen.port)
        }

        let allowedMethods = ["GET", "POST", "PUT", "PATCH", "DELETE"]
        var names = Set<String>()
        for route in config.routes {
            guard !route.name.isEmpty else { throw ConfigError.emptyRouteName }
            guard names.insert(route.name).inserted else {
                throw ConfigError.duplicateRouteName(route.name)
            }
            guard route.path.hasPrefix("/") else { throw ConfigError.invalidPath(route.path) }
            for method in route.methods {
                guard allowedMethods.contains(method.uppercased()) else {
                    throw ConfigError.invalidMethod(method)
                }
            }
            for destination in route.destinations {
                guard !destination.name.isEmpty else {
                    throw ConfigError.emptyDestinationName(route.name)
                }
                guard let url = URL(string: destination.url),
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else {
                    throw ConfigError.invalidDestinationURL(destination.name, destination.url)
                }
                guard (0...5).contains(destination.retries) else {
                    throw ConfigError.invalidRetries(destination.retries)
                }
            }
        }
    }
}
