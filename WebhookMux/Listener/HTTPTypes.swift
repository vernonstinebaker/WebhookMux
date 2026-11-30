import Foundation

nonisolated struct HTTPRequest: Sendable, Equatable {
    var method: String
    var target: String
    var headers: [String: String]
    var body: Data

    var path: String {
        String(target.split(separator: "?", maxSplits: 1).first ?? Substring(target))
    }

    var queryItems: [URLQueryItem] {
        guard let mark = target.firstIndex(of: "?") else { return [] }
        let query = String(target[target.index(after: mark)...])
        return URLComponents(string: "?\(query)")?.queryItems ?? []
    }
}

nonisolated struct HTTPResponse: Sendable, Equatable {
    var status: Int
    var body: Data
    var contentType: String

    init(status: Int, body: Data, contentType: String = "application/json; charset=utf-8") {
        self.status = status
        self.body = body
        self.contentType = contentType
    }
}

nonisolated enum HTTPParseError: Error, Equatable {
    case incomplete
    case invalidRequestLine
    case oversizedBody
}

/// Minimal HTTP/1.1 request parser for the local listener. Requires a Content-Length
/// for bodies; chunked encoding is intentionally unsupported for this local utility.
nonisolated func parseHTTPRequest(_ data: Data) throws -> HTTPRequest {
    let separator = Data("\r\n\r\n".utf8)
    guard let range = data.range(of: separator) else { throw HTTPParseError.incomplete }
    let headerEnd = range.lowerBound
    let bodyStart = range.upperBound
    guard let headerText = String(data: data[..<headerEnd], encoding: .utf8) else {
        throw HTTPParseError.invalidRequestLine
    }
    let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
    guard let first = lines.first else { throw HTTPParseError.invalidRequestLine }
    let parts = first.split(separator: " ", omittingEmptySubsequences: true)
    guard parts.count == 3 else { throw HTTPParseError.invalidRequestLine }

    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
        guard let colon = line.firstIndex(of: ":") else { continue }
        let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces).lowercased()
        let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { headers[name] = value }
    }

    let declaredLength = Int(headers["content-length"] ?? "0") ?? 0
    guard declaredLength >= 0, declaredLength <= 4 * 1024 * 1024 else {
        throw HTTPParseError.oversizedBody
    }
    let available = data.count - bodyStart
    guard available >= declaredLength else { throw HTTPParseError.incomplete }

    return HTTPRequest(
        method: String(parts[0]).uppercased(),
        target: String(parts[1]),
        headers: headers,
        body: Data(data[bodyStart ..< (bodyStart + declaredLength)])
    )
}

nonisolated enum RouteMatchResult: Equatable, Sendable {
    case matched(Route)
    case notFound
    case methodNotAllowed
}

nonisolated func matchRoute(_ config: MuxConfig, path: String, method: String) -> RouteMatchResult {
    guard let route = config.routes.first(where: { $0.path == path }) else { return .notFound }
    let upper = method.uppercased()
    if upper == "GET" && !config.listen.allowGET { return .methodNotAllowed }
    guard route.methods.contains(where: { $0.uppercased() == upper }) else {
        return .methodNotAllowed
    }
    return .matched(route)
}
