import Foundation

/// Which dictionary on a destination an entry editor operates on.
nonisolated enum EntryContainer: String {
    case fields
    case headers

    var sectionTitle: String {
        switch self {
        case .fields: "Body fields"
        case .headers: "Headers"
        }
    }

    var itemName: String {
        switch self {
        case .fields: "field"
        case .headers: "header"
        }
    }
}

/// The three supported value forms. `secret` stores an alias only; values are
/// never shown or required by the field/header editor.
nonisolated enum EntryKind: Int, CaseIterable {
    case literal
    case variable
    case secret

    var label: String {
        switch self {
        case .literal: "literal"
        case .variable: "$VAR"
        case .secret: "secret"
        }
    }
}

/// A fresh, identifiable draft per sheet presentation. Add starts empty; edit is
/// prefilled from the existing value. `originalKey` keeps identity stable while
/// the user renames a key, because config models derive their id from the key.
nonisolated struct EntryDraft: Identifiable, Equatable {
    let id: UUID
    let originalKey: String?
    var key: String
    var kind: EntryKind
    var value: String

    init(
        id: UUID = UUID(),
        originalKey: String? = nil,
        key: String = "",
        kind: EntryKind = .literal,
        value: String = ""
    ) {
        self.id = id
        self.originalKey = originalKey
        self.key = key
        self.kind = kind
        self.value = value
    }

    init(key: String, spec: ValueSpec) {
        let kind: EntryKind
        let value: String
        switch spec {
        case .literal(let text):
            kind = .literal
            value = text
        case .variable(let name):
            kind = .variable
            value = name
        case .secret(let alias):
            kind = .secret
            value = alias
        }
        self.init(originalKey: key, key: key, kind: kind, value: value)
    }

    /// For `secret`, `value` is the Keychain alias, never a secret value.
    var spec: ValueSpec {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .literal: return .literal(trimmed)
        case .variable: return .variable(trimmed)
        case .secret: return .secret(trimmed)
        }
    }
}

/// Draft behind the add/edit route dialog. `originalID` is nil for a new route.
nonisolated struct RouteDraft: Identifiable, Equatable {
    let id: UUID
    let originalID: String?
    var name: String
    var path: String
    var methods: String

    init(
        id: UUID = UUID(),
        originalID: String? = nil,
        name: String = "",
        path: String = "",
        methods: String = ""
    ) {
        self.id = id
        self.originalID = originalID
        self.name = name
        self.path = path
        self.methods = methods
    }

    init(route: Route) {
        self.init(
            originalID: route.id,
            name: route.name,
            path: route.path,
            methods: route.methods.joined(separator: ", ")
        )
    }

    static func parseMethods(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespaces).uppercased() }
            .filter { !$0.isEmpty }
    }

    var parsedMethods: [String] { Self.parseMethods(methods) }
}

/// Draft behind the add/edit destination dialog. Body fields and headers are
/// managed by their own dialogs, so they carry over unchanged on edit.
nonisolated struct DestinationDraft: Identifiable, Equatable {
    let id: UUID
    let originalID: String?
    var name: String
    var enabled: Bool
    var url: String
    var method: String
    var contentType: String
    var retries: Int
    var bodyMode: BodyMode

    init(
        id: UUID = UUID(),
        originalID: String? = nil,
        name: String = "",
        enabled: Bool = true,
        url: String = "",
        method: String = "",
        contentType: String = "",
        retries: Int = 2,
        bodyMode: BodyMode = .json
    ) {
        self.id = id
        self.originalID = originalID
        self.name = name
        self.enabled = enabled
        self.url = url
        self.method = method
        self.contentType = contentType
        self.retries = retries
        self.bodyMode = bodyMode
    }

    init(destination: Destination) {
        self.init(
            originalID: destination.id,
            name: destination.name,
            enabled: destination.enabled,
            url: destination.url,
            method: destination.method,
            contentType: destination.contentType,
            retries: destination.retries,
            bodyMode: destination.body.mode
        )
    }
}

/// Identifiable payload for a field/header delete confirmation.
nonisolated struct EntryRemoval: Identifiable {
    let id = UUID()
    let key: String
    let container: EntryContainer
}

/// Identifiable payload for a secret delete confirmation.
nonisolated struct SecretRemoval: Identifiable {
    let id = UUID()
    let alias: String
}

/// Rows show only the URL host; a full URL can contain credentials or tokens.
nonisolated func urlHost(_ value: String) -> String {
    URL(string: value)?.host ?? "Invalid URL"
}
