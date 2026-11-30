import Foundation

/// Body construction strategy for a destination.
nonisolated enum BodyMode: String, Codable, Sendable, CaseIterable {
    case passthrough
    case fields
    case json
}

/// A single value in a destination body or header. Exactly one of the three cases
/// is present on disk: `literal`, `var` (incoming variable) or `secret` (alias).
nonisolated enum ValueSpec: Codable, Equatable, Sendable {
    case literal(String)
    case variable(String)
    case secret(String)

    private enum Keys: String, CodingKey, CaseIterable {
        case literal
        case variable = "var"
        case secret
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        let present = Keys.allCases.filter { container.contains($0) }
        guard present.count == 1 else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath,
                debugDescription: "value must contain exactly one of literal, var or secret"
            ))
        }
        switch present[0] {
        case .literal: self = .literal(try container.decode(String.self, forKey: .literal))
        case .variable: self = .variable(try container.decode(String.self, forKey: .variable))
        case .secret: self = .secret(try container.decode(String.self, forKey: .secret))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        switch self {
        case .literal(let value): try container.encode(value, forKey: .literal)
        case .variable(let name): try container.encode(name, forKey: .variable)
        case .secret(let alias): try container.encode(alias, forKey: .secret)
        }
    }

    /// The Keychain alias, when this value references a secret.
    var secretAlias: String? {
        if case .secret(let alias) = self { return alias }
        return nil
    }
}

nonisolated struct ListenConfig: Codable, Equatable, Sendable {
    var host: String
    var port: Int
    var allowGET: Bool
}

nonisolated struct BodySpec: Codable, Equatable, Sendable {
    var mode: BodyMode
    var fields: [String: ValueSpec]
}

nonisolated struct Destination: Codable, Equatable, Sendable, Identifiable {
    var name: String
    var enabled: Bool
    var url: String
    var method: String
    var contentType: String
    var body: BodySpec
    var headers: [String: ValueSpec]
    var retries: Int

    var id: String { name }
}

nonisolated struct Route: Codable, Equatable, Sendable, Identifiable {
    var name: String
    var path: String
    var methods: [String]
    var destinations: [Destination]

    var id: String { name }
}

nonisolated struct MuxConfig: Codable, Equatable, Sendable {
    var listen: ListenConfig
    var routes: [Route]
}
