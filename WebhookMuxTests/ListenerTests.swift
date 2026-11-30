import Foundation
import Testing
@testable import WebhookMux

@Suite struct ListenerTests {
    private func rawRequest(
        method: String = "POST",
        target: String = "/ping",
        headers: [String: String] = [:],
        body: String = ""
    ) -> Data {
        var lines = ["\(method) \(target) HTTP/1.1"]
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            lines.append("\(name): \(value)")
        }
        lines.append("Content-Length: \(body.utf8.count)")
        lines.append("")
        lines.append("")
        var data = Data(lines.joined(separator: "\r\n").utf8)
        data.append(Data(body.utf8))
        return data
    }

    @Test func parsesRequestLineHeadersAndQuery() throws {
        let request = try parseHTTPRequest(rawRequest(
            target: "/ping?wait=true",
            headers: ["Content-Type": "application/x-www-form-urlencoded", "X-Test": " yes "],
            body: "A=1"
        ))
        #expect(request.method == "POST")
        #expect(request.path == "/ping")
        #expect(request.queryItems.contains { $0.name == "wait" && $0.value == "true" })
        #expect(request.headers["content-type"] == "application/x-www-form-urlencoded")
        #expect(request.headers["x-test"] == "yes")
        #expect(String(data: request.body, encoding: .utf8) == "A=1")
    }

    @Test func incompleteBodyIsReported() {
        let data = Data("POST /ping HTTP/1.1\r\nContent-Length: 10\r\n\r\nshort".utf8)
        #expect(throws: HTTPParseError.incomplete) { try parseHTTPRequest(data) }
    }

    @Test func routeMatchingIsExactAndMethodAware() throws {
        let config = ConfigStore.sample()
        #expect(matchRoute(config, path: "/ping", method: "POST") == .matched(config.routes[0]))
        #expect(matchRoute(config, path: "/nope", method: "POST") == .notFound)
        #expect(matchRoute(config, path: "/ping", method: "GET") == .methodNotAllowed)
        #expect(matchRoute(config, path: "/ping", method: "DELETE") == .methodNotAllowed)

        var allowedGET = config
        allowedGET.listen.allowGET = true
        allowedGET.routes[0].methods = ["POST", "GET"]
        #expect(matchRoute(allowedGET, path: "/ping", method: "GET") == .matched(allowedGET.routes[0]))
    }

    @Test func formParsingHandlesPlusAndPercentEscapes() {
        let request = HTTPRequest(
            method: "POST",
            target: "/ping",
            headers: ["content-type": "application/x-www-form-urlencoded"],
            body: Data("MESSAGE=Disk+low%21&URL=https%3A%2F%2Fexample.invalid&EMPTY=".utf8)
        )
        let payload = parseIncomingBody(request)
        #expect(payload.fields["MESSAGE"] == "Disk low!")
        #expect(payload.fields["URL"] == "https://example.invalid")
        #expect(payload.fields["EMPTY"] == "")
    }

    @Test func jsonParsingProducesFlatStringFields() {
        let request = HTTPRequest(
            method: "POST",
            target: "/ping",
            headers: ["content-type": "application/json"],
            body: Data(#"{"MESSAGE":"Disk low","COUNT":42,"OK":true,"NIL":null}"#.utf8)
        )
        let fields = parseIncomingBody(request).fields
        #expect(fields["MESSAGE"] == "Disk low")
        #expect(fields["COUNT"] == "42")
        #expect(fields["OK"] == "true")
        #expect(fields["NIL"] == "")
    }

    @Test func passthroughPreservesRawBytes() {
        let request = HTTPRequest(
            method: "POST",
            target: "/script",
            headers: ["content-type": "application/octet-stream"],
            body: Data([0x00, 0x01, 0xFF])
        )
        let payload = parseIncomingBody(request)
        #expect(payload.raw == Data([0x00, 0x01, 0xFF]))
        #expect(payload.fields.isEmpty)
        #expect(payload.contentType == "application/octet-stream")
    }
}
