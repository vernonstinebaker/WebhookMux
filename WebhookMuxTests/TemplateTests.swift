import Foundation
import Testing
@testable import WebhookMux

@Suite struct TemplateTests {
    private let variables = ["MESSAGE": "Disk low", "NAME": "Mac mini"]

    @Test func resolvesLiteralVariableAndSecret() {
        let secrets = MockSecrets(["api-key": "s3cr3t"])
        #expect(resolveValue(.literal("hi"), variables: variables, secrets: secrets).value == "hi")
        #expect(resolveValue(.variable("MESSAGE"), variables: variables, secrets: secrets).value == "Disk low")
        #expect(resolveValue(.secret("api-key"), variables: variables, secrets: secrets).value == "s3cr3t")
    }

    @Test func missingVariableIsEmptyWithWarning() {
        let result = resolveValue(.variable("ABSENT"), variables: variables, secrets: MockSecrets())
        #expect(result.value == "")
        #expect(result.warnings == ["variable ABSENT missing"])
    }

    @Test func variableLookupIsCaseSensitive() {
        let variables = ["message": "site down"]
        let secrets = MockSecrets()
        #expect(resolveValue(.variable("message"), variables: variables, secrets: secrets).value == "site down")
        let uppercase = resolveValue(.variable("MESSAGE"), variables: variables, secrets: secrets)
        #expect(uppercase.value == "")
        #expect(uppercase.warnings == ["variable MESSAGE missing"])
    }

    @Test func missingSecretIsSkippedWithoutValue() {
        let result = resolveValue(.secret("unset"), variables: variables, secrets: MockSecrets())
        #expect(result.value == nil)
        #expect(result.warnings == ["secret alias unset unset"])
    }

    @Test func fieldsBodyPercentEncodesValues() throws {
        let body = BodySpec(mode: .fields, fields: [
            "message": .variable("MESSAGE"),
            "fixed": .literal("a+b & c"),
        ])
        let built = try buildBody(body, variables: variables, secrets: MockSecrets(), incoming: IncomingPayload(fields: variables, raw: Data(), contentType: ""))
        #expect(built.contentType == "application/x-www-form-urlencoded")
        let text = String(data: built.data, encoding: .utf8)
        #expect(text == "fixed=a%2Bb%20%26%20c&message=Disk%20low")
    }

    @Test func jsonBodyEscapesQuotesAndNewlines() throws {
        let vars = ["MESSAGE": "He said \"hi\"\nnext"]
        let body = BodySpec(mode: .json, fields: ["message": .variable("MESSAGE")])
        let built = try buildBody(body, variables: vars, secrets: MockSecrets(), incoming: IncomingPayload(fields: vars, raw: Data(), contentType: ""))
        #expect(built.contentType == "application/json")
        let object = try JSONSerialization.jsonObject(with: built.data) as? [String: String]
        #expect(object?["message"] == "He said \"hi\"\nnext")
    }

    @Test func passthroughReturnsIncomingBytesAndContentType() throws {
        let incoming = IncomingPayload(fields: [:], raw: Data([0x01, 0x02]), contentType: "application/octet-stream")
        let built = try buildBody(BodySpec(mode: .passthrough, fields: [:]), variables: variables, secrets: MockSecrets(), incoming: incoming)
        #expect(built.data == Data([0x01, 0x02]))
        #expect(built.contentType == "application/octet-stream")
    }

    @Test func headersSkipMissingSecrets() {
        let headers: [String: ValueSpec] = [
            "Authorization": .secret("grok-bearer"),
            "X-Route": .literal("ping"),
        ]
        let (resolved, warnings) = resolveHeaders(headers, variables: variables, secrets: MockSecrets())
        #expect(resolved == ["X-Route": "ping"])
        #expect(warnings.count == 1)
    }

    @Test func authorizationHeaderPrefixesBearerWhenMissing() {
        let headers: [String: ValueSpec] = [
            "Authorization": .secret("grok-bearer"),
        ]
        let (resolved, warnings) = resolveHeaders(
            headers,
            variables: variables,
            secrets: MockSecrets(["grok-bearer": "raw-wake-key"])
        )
        #expect(resolved["Authorization"] == "Bearer raw-wake-key")
        #expect(warnings.isEmpty)
    }

    @Test func authorizationHeaderKeepsAnExistingScheme() {
        let headers: [String: ValueSpec] = [
            "Authorization": .secret("grok-bearer"),
        ]
        let (resolved, _) = resolveHeaders(
            headers,
            variables: variables,
            secrets: MockSecrets(["grok-bearer": "Bearer already-prefixed"])
        )
        #expect(resolved["Authorization"] == "Bearer already-prefixed")
    }
}
