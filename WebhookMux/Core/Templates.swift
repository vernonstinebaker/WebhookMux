import Foundation

nonisolated struct Resolution: Sendable, Equatable {
    var value: String?
    var warnings: [String]
}

/// Missing variables resolve to an empty string with a warning. Missing secret
/// aliases resolve to nil so the caller can skip the field/header entirely.
nonisolated func resolveValue(
    _ spec: ValueSpec,
    variables: [String: String],
    secrets: SecretProviding
) -> Resolution {
    switch spec {
    case .literal(let value):
        return Resolution(value: value, warnings: [])
    case .variable(let name):
        if let value = variables[name] {
            return Resolution(value: value, warnings: [])
        }
        return Resolution(value: "", warnings: ["variable \(name) missing"])
    case .secret(let alias):
        if let value = secrets.value(for: alias) {
            return Resolution(value: value, warnings: [])
        }
        // Never include the alias value (there is none) or any secret material here.
        return Resolution(value: nil, warnings: ["secret alias \(alias) unset"])
    }
}

nonisolated func resolveHeaders(
    _ headers: [String: ValueSpec],
    variables: [String: String],
    secrets: SecretProviding
) -> ([String: String], [String]) {
    var resolved: [String: String] = [:]
    var warnings: [String] = []
    for name in headers.keys.sorted() {
        let result = resolveValue(headers[name]!, variables: variables, secrets: secrets)
        warnings.append(contentsOf: result.warnings)
        if let value = result.value {
            if name.caseInsensitiveCompare("Authorization") == .orderedSame {
                resolved[name] = authorizationValue(value)
            } else {
                resolved[name] = value
            }
        }
    }
    return (resolved, warnings)
}

/// Cursor routine webhooks expect `Authorization: Bearer <key>`. If the stored
/// secret already has an auth scheme, leave it alone.
nonisolated func authorizationValue(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    if let firstSpace = trimmed.firstIndex(of: " ") {
        let scheme = trimmed[..<firstSpace]
        if !scheme.isEmpty, scheme.unicodeScalars.allSatisfy({ CharacterSet.letters.contains($0) }) {
            return trimmed
        }
    }
    return "Bearer \(trimmed)"
}

nonisolated func buildBody(
    _ body: BodySpec,
    variables: [String: String],
    secrets: SecretProviding,
    incoming: IncomingPayload
) throws -> (data: Data, contentType: String, warnings: [String]) {
    switch body.mode {
    case .passthrough:
        return (incoming.raw, incoming.contentType, [])
    case .fields:
        var pairs: [String] = []
        var warnings: [String] = []
        for key in body.fields.keys.sorted() {
            let result = resolveValue(body.fields[key]!, variables: variables, secrets: secrets)
            warnings.append(contentsOf: result.warnings)
            guard let value = result.value else { continue }
            pairs.append("\(formEncode(key))=\(formEncode(value))")
        }
        let text = pairs.joined(separator: "&")
        return (Data(text.utf8), "application/x-www-form-urlencoded", warnings)
    case .json:
        var object: [String: Any] = [:]
        var warnings: [String] = []
        for key in body.fields.keys.sorted() {
            let result = resolveValue(body.fields[key]!, variables: variables, secrets: secrets)
            warnings.append(contentsOf: result.warnings)
            guard let value = result.value else { continue }
            object[key] = value
        }
        // JSONSerialization escapes quotes, newlines and control characters.
        let data = try JSONSerialization.data(withJSONObject: object, options: [])
        return (data, "application/json", warnings)
    }
}

private nonisolated func formEncode(_ value: String) -> String {
    let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~".utf8)
    var output = ""
    for byte in Array(value.utf8) {
        if allowed.contains(byte) {
            output.append(Character(UnicodeScalar(byte)))
        } else {
            output.append(String(format: "%%%02X", byte))
        }
    }
    return output
}
