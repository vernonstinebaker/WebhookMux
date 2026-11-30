import Foundation
import Testing
@testable import WebhookMux

@Suite struct EditDraftsTests {
    @Test func routesParseMethodsCaseInsensitively() {
        #expect(RouteDraft.parseMethods("post, PUT , get") == ["POST", "PUT", "GET"])
        #expect(RouteDraft.parseMethods(" , ") == [])
        #expect(RouteDraft.parseMethods("POST") == ["POST"])
    }

    @Test func routeDraftPrefillsFromExistingRoute() {
        let route = ConfigStore.sample().routes[0]
        let draft = RouteDraft(route: route)
        #expect(draft.originalID == route.id)
        #expect(draft.name == route.name)
        #expect(draft.path == route.path)
        #expect(draft.parsedMethods == route.methods)
    }

    @Test func destinationDraftPrefillsPropertiesOnly() {
        let destination = ConfigStore.sample().routes[0].destinations[0]
        let draft = DestinationDraft(destination: destination)
        #expect(draft.originalID == destination.id)
        #expect(draft.enabled == destination.enabled)
        #expect(draft.retries == destination.retries)
        #expect(draft.bodyMode == destination.body.mode)
        #expect(draft.url == destination.url)

        let blank = DestinationDraft()
        #expect(blank.originalID == nil)
        #expect(blank.name.isEmpty)
        #expect(blank.url.isEmpty)
    }

    @Test(arguments: [
        (EntryKind.literal, ValueSpec.literal("hello")),
        (.variable, .variable("MESSAGE")),
        (.secret, .secret("pushover-token")),
    ])
    func entryDraftMapsKindsToSpecs(kind: EntryKind, spec: ValueSpec) {
        let draft = EntryDraft(kind: kind, value: "hello")
        // The value used below matches the spec's payload for each case.
        let value: String
        switch spec {
        case .literal(let text), .variable(let text), .secret(let text): value = text
        }
        var adjusted = draft
        adjusted.value = value
        #expect(adjusted.spec == spec)
    }

    @Test func secretEntryDraftStoresAliasNotValue() {
        let draft = EntryDraft(key: "token", spec: .secret(SecretAlias.pushoverToken))
        #expect(draft.kind == .secret)
        #expect(draft.value == SecretAlias.pushoverToken)
        #expect(draft.spec == .secret(SecretAlias.pushoverToken))
    }

    @Test func urlHostNeverReturnsTheFullURL() {
        #expect(urlHost("https://example.invalid/route?token=abc") == "example.invalid")
        #expect(urlHost("not a url") == "Invalid URL")
    }
}
