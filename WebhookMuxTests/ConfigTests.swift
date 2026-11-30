import Foundation
import Testing
@testable import WebhookMux

@Suite struct ConfigTests {
    private func makeTempDirectory() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func codableRoundTripPreservesAllFields() throws {
        let config = ConfigStore.sample()
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(MuxConfig.self, from: data)
        #expect(decoded == config)
    }

    @Test func sampleConfigMatchesLivePingCutover() throws {
        let config = ConfigStore.sample()
        let ping = try #require(config.routes.first { $0.name == "Ping" })
        #expect(ping.path == "/ping")
        #expect(ping.methods == ["POST"])

        let pushover = try #require(ping.destinations.first { $0.name == "Pushover" })
        #expect(pushover.enabled == true)
        #expect(pushover.body.mode == .fields)
        #expect(pushover.body.fields["token"]?.secretAlias == SecretAlias.pushoverToken)
        #expect(pushover.body.fields["user"]?.secretAlias == SecretAlias.pushoverUser)
        #expect(pushover.body.fields["message"] == .variable("message"))
        #expect(pushover.headers.isEmpty)

        let grok = try #require(ping.destinations.first { $0.name == "Grok Bot" })
        #expect(grok.enabled == true)
        #expect(grok.url == "https://api2.cursor.sh/automations/webhook/YOUR-WEBHOOK-ID")
        #expect(grok.body.mode == .json)
        #expect(grok.contentType == "application/json")
        #expect(grok.body.fields["message"] == .variable("message"))
        #expect(grok.headers["Authorization"]?.secretAlias == SecretAlias.grokBearer)

        let text = String(decoding: try JSONEncoder().encode(config), as: UTF8.self)
        #expect(!text.localizedCaseInsensitiveContains("bearer "))
        #expect(!text.contains("api.x.ai"))
        #expect(text.contains("grok-bearer"))
        #expect(!text.contains("MESSAGE"))
        #expect(!text.contains("127.0.0.1:8793"))
    }

    @Test func valueSpecAcceptsExactlyOneKey() throws {
        let literal = try JSONDecoder().decode(ValueSpec.self, from: Data(#"{"literal":"hi"}"#.utf8))
        #expect(literal == .literal("hi"))
        let variable = try JSONDecoder().decode(ValueSpec.self, from: Data(#"{"var":"MESSAGE"}"#.utf8))
        #expect(variable == .variable("MESSAGE"))

        let ambiguous = Data(#"{"literal":"a","var":"B"}"#.utf8)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(ValueSpec.self, from: ambiguous)
        }
    }

    @Test func atomicSaveLeavesNoTempFile() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("config.json"))

        try store.save(ConfigStore.sample())
        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".tmp") }
        #expect(leftovers.isEmpty)

        let reloaded = try store.load()
        #expect(reloaded == ConfigStore.sample())
    }

    @Test func loadMissingFileReturnsSampleWithoutWriting() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("config.json"))

        #expect(try store.load() == ConfigStore.sample())
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    @Test func invalidConfigIsRejectedBeforeWrite() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("config.json"))

        var badPort = ConfigStore.sample()
        badPort.listen.port = 0
        #expect(throws: ConfigError.invalidPort(0)) { try store.save(badPort) }
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))

        var badPath = ConfigStore.sample()
        badPath.routes[0].path = "ping"
        #expect(throws: ConfigError.invalidPath("ping")) { try store.save(badPath) }

        var duplicate = ConfigStore.sample()
        duplicate.routes.append(duplicate.routes[0])
        #expect(throws: ConfigError.duplicateRouteName("Ping")) { try store.save(duplicate) }

        var badURL = ConfigStore.sample()
        badURL.routes[0].destinations[0].url = "ftp://example.invalid"
        #expect(throws: ConfigError.self) { try store.save(badURL) }
    }

    @Test func malformedStoredConfigIsRejectedOnLoad() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ConfigStore(fileURL: directory.appendingPathComponent("config.json"))
        try Data("not json".utf8).write(to: store.fileURL)
        #expect(throws: DecodingError.self) { try store.load() }
    }
}
