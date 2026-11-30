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

    @Test func loadsSampleAndPersistsRouteEdits() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let store = MuxStore(
            configURL: configURL,
            secrets: MockSecrets(),
            logFileURL: directory.appendingPathComponent("deliveries.jsonl")
        )

        #expect(store.config.routes.count == 1)
        store.addRoute()
        #expect(store.config.routes.count == 2)
        let reloaded = try ConfigStore(fileURL: configURL).load()
        #expect(reloaded.routes.count == 2)

        store.removeRoute(id: "Route 2")
        #expect(store.config.routes.count == 1)
    }

    @Test func secretValuesNeverEnterConfigFile() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let configURL = directory.appendingPathComponent("config.json")
        let store = MuxStore(
            configURL: configURL,
            secrets: MockSecrets(),
            logFileURL: directory.appendingPathComponent("deliveries.jsonl")
        )

        store.setSecret("top-secret-value", alias: SecretAlias.pushoverToken)
        store.save()
        #expect(store.aliases.contains(SecretAlias.pushoverToken))
        let text = try String(contentsOf: configURL, encoding: .utf8)
        #expect(!text.contains("top-secret-value"))
        #expect(text.contains(SecretAlias.pushoverToken))
    }

    @Test func addAndRemoveDestination() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = MuxStore(
            configURL: directory.appendingPathComponent("config.json"),
            secrets: MockSecrets(),
            logFileURL: directory.appendingPathComponent("deliveries.jsonl")
        )

        let routeID = store.config.routes[0].id
        store.addDestination(to: routeID)
        #expect(store.config.routes[0].destinations.count == 3)
        let destinationID = store.config.routes[0].destinations[2].id
        store.removeDestination(routeID: routeID, destinationID: destinationID)
        #expect(store.config.routes[0].destinations.count == 2)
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
