import Foundation
import Testing
@testable import WebhookMux

@Suite struct MuxStoreTests {
    private func tempDirectory() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxStore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeStore(in directory: URL) -> MuxStore {
        MuxStore(
            configURL: directory.appendingPathComponent("config.json"),
            secrets: MockSecrets(),
            logFileURL: directory.appendingPathComponent("deliveries.jsonl")
        )
    }

    @Test func testEventBodyMatchesLivePingPayload() {
        #expect(MuxStore.testEventFormBody == "message=Test%20event")
        #expect(!MuxStore.testEventFormBody.contains("MESSAGE="))
    }

    @Test func loadsSampleAndPersistsRouteEdits() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let store = makeStore(in: directory)

        #expect(store.config.routes.count == 1)
        #expect(store.upsertRoute(RouteDraft(
            name: "Route 2",
            path: "/route-2",
            methods: "POST"
        )))
        #expect(store.config.routes.count == 2)
        let reloaded = try ConfigStore(fileURL: configURL).load()
        #expect(reloaded.routes.count == 2)

        store.removeRoute(id: "Route 2")
        #expect(store.config.routes.count == 1)
    }

    @Test func addAndEditRoutePreservesDestinations() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)

        #expect(store.upsertRoute(RouteDraft(
            name: "Second",
            path: "/second",
            methods: "post, put"
        )))
        let added = try #require(store.config.routes.first { $0.id == "Second" })
        #expect(added.methods == ["POST", "PUT"])

        var draft = RouteDraft(route: added)
        draft.name = "Renamed"
        draft.path = "/renamed"
        #expect(store.upsertRoute(draft))
        let edited = try #require(store.config.routes.first { $0.id == "Renamed" })
        #expect(edited.path == "/renamed")
        #expect(edited.destinations.isEmpty)
        #expect(store.config.routes.count == 2)
    }

    @Test func invalidRouteEditIsRejectedWithoutMutation() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)
        let before = store.config

        var draft = RouteDraft(route: store.config.routes[0])
        draft.path = "missing-slash"
        #expect(!store.upsertRoute(draft))
        #expect(store.config == before)
        #expect(store.editError != nil)

        var duplicate = RouteDraft(route: store.config.routes[0])
        #expect(store.upsertRoute(RouteDraft(name: "Other", path: "/other", methods: "POST")))
        duplicate.name = "Other"
        #expect(!store.upsertRoute(duplicate))
        #expect(store.config.routes.count == 2)
    }

    @Test func secretValuesNeverEnterConfigFile() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let store = makeStore(in: directory)

        store.setSecret("unit-test-placeholder", alias: SecretAlias.pushoverToken)
        store.save()
        #expect(store.aliases.contains(SecretAlias.pushoverToken))
        let text = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!text.contains("unit-test-placeholder"))
        #expect(text.contains(SecretAlias.pushoverToken))
    }

    @Test func addAndRemoveDestination() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)

        let routeID = store.config.routes[0].id
        #expect(store.upsertDestination(DestinationDraft(
            name: "Destination 3",
            url: "http://127.0.0.1:8789/hook",
            method: "POST",
            contentType: "application/json"
        ), to: routeID))
        #expect(store.config.routes[0].destinations.count == 3)
        let destinationID = store.config.routes[0].destinations[2].id
        store.removeDestination(routeID: routeID, destinationID: destinationID)
        #expect(store.config.routes[0].destinations.count == 2)
    }

    @Test func togglingDestinationEnabledFlipsFlagAndPersists() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let store = makeStore(in: directory)
        let routeID = store.config.routes[0].id
        let destinationID = store.config.routes[0].destinations[0].id
        let otherEnabled = store.config.routes[0].destinations[1].enabled
        #expect(store.config.routes[0].destinations[0].enabled)

        #expect(store.toggleDestinationEnabled(routeID: routeID, destinationID: destinationID))
        #expect(!store.config.routes[0].destinations[0].enabled)
        var reloaded = try ConfigStore(fileURL: configURL).load()
        #expect(!reloaded.routes[0].destinations[0].enabled)
        #expect(reloaded.routes[0].destinations[1].enabled == otherEnabled)

        #expect(store.toggleDestinationEnabled(routeID: routeID, destinationID: destinationID))
        #expect(store.config.routes[0].destinations[0].enabled)
        reloaded = try ConfigStore(fileURL: configURL).load()
        #expect(reloaded.routes[0].destinations[0].enabled)

        #expect(!store.toggleDestinationEnabled(routeID: routeID, destinationID: "missing"))
        #expect(store.config.routes[0].destinations[0].enabled)
        #expect(store.editError != nil)
    }

    @Test func destinationEditKeepsFieldsHeadersAndRejectsDuplicates() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)
        let routeID = store.config.routes[0].id
        let original = store.config.routes[0].destinations[0]

        var draft = DestinationDraft(destination: original)
        draft.name = "Pushover Renamed"
        draft.enabled = false
        #expect(store.upsertDestination(draft, to: routeID))
        let edited = try #require(store.config.routes[0].destinations.first { $0.id == "Pushover Renamed" })
        #expect(!edited.enabled)
        #expect(edited.body.fields == original.body.fields)
        #expect(edited.headers == original.headers)

        var duplicate = DestinationDraft(destination: edited)
        duplicate.name = "Grok Bot"
        #expect(!store.upsertDestination(duplicate, to: routeID))
        #expect(store.editError != nil)
        #expect(store.config.routes[0].destinations.count == 2)

        var invalid = DestinationDraft(destination: edited)
        invalid.url = "ftp://example.invalid"
        #expect(!store.upsertDestination(invalid, to: routeID))
        #expect(store.config.routes[0].destinations.count == 2)
    }

    @Test func entryAddEditRenameAndDelete() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)
        let routeID = store.config.routes[0].id
        let routeIndex = 0
        let destinationIndex = 0

        #expect(store.upsertEntry(
            EntryDraft(key: "message", kind: .literal, value: "hello"),
            container: .fields,
            routeIndex: routeIndex,
            destinationIndex: destinationIndex
        ))
        #expect(store.config.routes[0].destinations[0].body.fields["message"] == .literal("hello"))

        let secretDraft = EntryDraft(originalKey: "message", key: "message", kind: .secret, value: SecretAlias.pushoverToken)
        #expect(store.upsertEntry(
            secretDraft,
            container: .fields,
            routeIndex: routeIndex,
            destinationIndex: destinationIndex
        ))
        #expect(store.config.routes[0].destinations[0].body.fields["message"]?.secretAlias == SecretAlias.pushoverToken)

        let renamed = EntryDraft(originalKey: "message", key: "token", kind: .secret, value: SecretAlias.pushoverToken)
        #expect(store.upsertEntry(
            renamed,
            container: .fields,
            routeIndex: routeIndex,
            destinationIndex: destinationIndex
        ))
        #expect(store.config.routes[0].destinations[0].body.fields["message"] == nil)
        #expect(store.config.routes[0].destinations[0].body.fields["token"]?.secretAlias == SecretAlias.pushoverToken)

        #expect(store.upsertEntry(
            EntryDraft(key: "X-Route", kind: .literal, value: "ping"),
            container: .headers,
            routeIndex: routeIndex,
            destinationIndex: destinationIndex
        ))
        #expect(store.config.routes[0].destinations[0].headers["X-Route"] == .literal("ping"))

        store.removeEntry(key: "token", container: .fields, routeIndex: routeIndex, destinationIndex: destinationIndex)
        store.removeEntry(key: "X-Route", container: .headers, routeIndex: routeIndex, destinationIndex: destinationIndex)
        #expect(store.config.routes[0].destinations[0].body.fields["token"] == nil)
        #expect(store.config.routes[0].destinations[0].headers["X-Route"] == nil)
        #expect(store.config.routes[0].id == routeID)
    }

    @Test func secretEntryRequiresAliasAndEmptyKeyIsRejected() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeStore(in: directory)
        let before = store.config

        #expect(!store.upsertEntry(
            EntryDraft(key: "   ", kind: .literal, value: "x"),
            container: .fields,
            routeIndex: 0,
            destinationIndex: 0
        ))
        #expect(!store.upsertEntry(
            EntryDraft(key: "token", kind: .secret, value: "   "),
            container: .fields,
            routeIndex: 0,
            destinationIndex: 0
        ))
        #expect(store.config == before)
        #expect(store.editError != nil)
    }

    @Test func setSecretReportsSaveResult() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let logURL = directory.appendingPathComponent("deliveries.jsonl")

        let working = MuxStore(
            configURL: configURL,
            secrets: MockSecrets(),
            logFileURL: logURL
        )
        #expect(working.setSecret("unit-test-value", alias: SecretAlias.pushoverToken))
        #expect(working.aliases.contains(SecretAlias.pushoverToken))
        #expect(working.status.contains(SecretAlias.pushoverToken))

        let failing = MuxStore(
            configURL: configURL,
            secrets: FailingSecrets(),
            logFileURL: logURL
        )
        #expect(!failing.setSecret("unit-test-value", alias: SecretAlias.grokBearer))
        #expect(failing.aliases.isEmpty)
        #expect(failing.status.hasPrefix("Could not set secret"))
    }

    @Test func replacingAnAliasKeepsOneRow() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MuxStore(
            configURL: directory.appendingPathComponent("config.json"),
            secrets: MockSecrets([SecretAlias.pushoverToken: "previous"]),
            logFileURL: directory.appendingPathComponent("deliveries.jsonl")
        )

        #expect(store.setSecret("replacement", alias: SecretAlias.pushoverToken))
        #expect(store.aliases == [SecretAlias.pushoverToken])
    }
}

private enum TestSecretError: Error { case unavailable }

private struct FailingSecrets: SecretProviding {
    var aliases: [String] { [] }
    func value(for alias: String) -> String? { nil }
    func setValue(_ value: String, for alias: String) throws { throw TestSecretError.unavailable }
    func deleteValue(for alias: String) throws {}
}
