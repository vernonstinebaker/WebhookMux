import Foundation

nonisolated struct IncomingPayload: Sendable, Equatable {
    var fields: [String: String]
    var raw: Data
    var contentType: String
}

nonisolated func parseIncomingBody(_ request: HTTPRequest) -> IncomingPayload {
    let contentType = request.headers["content-type"] ?? ""
    if contentType.localizedCaseInsensitiveContains("json") {
        return IncomingPayload(
            fields: parseJSONFields(request.body),
            raw: request.body,
            contentType: contentType
        )
    }
    if contentType.isEmpty
        || contentType.localizedCaseInsensitiveContains("application/x-www-form-urlencoded") {
        return IncomingPayload(
            fields: parseFormFields(request.body),
            raw: request.body,
            contentType: contentType
        )
    }
    return IncomingPayload(fields: [:], raw: request.body, contentType: contentType)
}

private nonisolated func parseFormFields(_ data: Data) -> [String: String] {
    guard let text = String(data: data, encoding: .utf8) else { return [:] }
    var result: [String: String] = [:]
    for pair in text.split(separator: "&", omittingEmptySubsequences: false) {
        guard let equals = pair.firstIndex(of: "=") else { continue }
        let key = decodeFormComponent(pair[..<equals])
        let value = decodeFormComponent(pair[pair.index(after: equals)...])
        if !key.isEmpty { result[key] = value }
    }
    return result
}

private nonisolated func decodeFormComponent(_ component: Substring) -> String {
    let bytes = Array(component.utf8)
    var output: [UInt8] = []
    var pendingPercentBytes: [UInt8] = []
    var index = 0
    while index < bytes.count {
        let byte = bytes[index]
        if byte == 0x2B { // '+' means space in form-urlencoded
            flush(&pendingPercentBytes, into: &output)
            output.append(0x20)
            index += 1
        } else if byte == 0x25, index + 2 < bytes.count,
                  let high = hexValue(bytes[index + 1]),
                  let low = hexValue(bytes[index + 2]) {
            pendingPercentBytes.append(high * 16 + low)
            index += 3
        } else {
            flush(&pendingPercentBytes, into: &output)
            output.append(byte)
            index += 1
        }
    }
    flush(&pendingPercentBytes, into: &output)
    return String(decoding: output, as: UTF8.self)
}

private nonisolated func flush(_ pending: inout [UInt8], into output: inout [UInt8]) {
    guard !pending.isEmpty else { return }
    output.append(contentsOf: pending)
    pending.removeAll(keepingCapacity: true)
}

private nonisolated func hexValue(_ byte: UInt8) -> UInt8? {
    switch byte {
    case 0x30...0x39: return byte - 0x30
    case 0x41...0x46: return byte - 0x41 + 10
    case 0x61...0x66: return byte - 0x61 + 10
    default: return nil
    }
}

private nonisolated func parseJSONFields(_ data: Data) -> [String: String] {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return [:]
    }
    var result: [String: String] = [:]
    for (key, value) in object {
        switch value {
        case let string as String: result[key] = string
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                result[key] = number.boolValue ? "true" : "false"
            } else {
                result[key] = number.stringValue
            }
        case is NSNull: result[key] = ""
        default:
            if let nested = try? JSONSerialization.data(withJSONObject: value),
               let text = String(data: nested, encoding: .utf8) {
                result[key] = text
            }
        }
    }
    return result
}
