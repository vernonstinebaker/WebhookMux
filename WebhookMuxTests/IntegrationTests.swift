import Foundation
import Network
import Testing
@testable import WebhookMux

/// A tiny real HTTP sink on an ephemeral loopback port. No external service and no
/// credentials are involved.
nonisolated final class LocalHTTPSink: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.vds.WebhookMux.test-sink")
    private let lock = NSLock()
    private var listener: NWListener?
    private var recorded: [HTTPRequest] = []

    var port: UInt16 { listener?.port?.rawValue ?? 0 }

    func start() throws {
        let nwListener = try NWListener(using: .tcp)
        let ready = DispatchSemaphore(value: 0)
        nwListener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled: ready.signal()
            default: break
            }
        }
        nwListener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            connection.start(queue: self.queue)
            self.receive(connection: connection, buffer: Data())
        }
        nwListener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success else {
            throw ListenerError.notReady
        }
        self.listener = nwListener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    var requests: [HTTPRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func receive(connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
            [weak self] data, _, isComplete, error in
            guard let self else { return }
            var current = buffer
            if let data { current.append(data) }
            if error != nil || isComplete {
                connection.cancel()
                return
            }
            do {
                let request = try parseHTTPRequest(current)
                self.lock.lock()
                self.recorded.append(request)
                self.lock.unlock()
                self.respond(request: request, on: connection)
            } catch HTTPParseError.incomplete {
                self.receive(connection: connection, buffer: current)
            } catch {
                connection.cancel()
            }
        }
    }

    private func respond(request: HTTPRequest, on connection: NWConnection) {
        let body = Data(#"{"ok":true}"#.utf8)
        let lines = [
            "HTTP/1.1 200 OK",
            "Content-Type: application/json",
            "Content-Length: \(body.count)",
            "Connection: close",
            "",
            "",
        ]
        var bytes = Data(lines.joined(separator: "\r\n").utf8)
        bytes.append(body)
        connection.send(content: bytes, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

@Suite struct IntegrationTests {
    private func tempDirectory() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxIntegration-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func formPostFansOutToBothLocalSinks() async throws {
        let pushoverSink = LocalHTTPSink()
        let grokSink = LocalHTTPSink()
        try pushoverSink.start()
        try grokSink.start()
        defer { pushoverSink.stop(); grokSink.stop() }

        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        var config = ConfigStore.sample()
        config.routes[0].destinations[0].url = "http://127.0.0.1:\(pushoverSink.port)/pushover"
        config.routes[0].destinations[1].url = "http://127.0.0.1:\(grokSink.port)/wake"
        let fixedConfig = config

        let secrets = MockSecrets([
            SecretAlias.pushoverToken: "test-token",
            SecretAlias.pushoverUser: "test-user",
            SecretAlias.grokBearer: "test-wake-key",
        ])
        let logURL = directory.appendingPathComponent("deliveries.jsonl")
        let log = DeliveryLog(fileURL: logURL)
        let service = DeliveryService(
            sender: URLSessionSender(),
            secrets: secrets,
            log: log,
            sleep: { _ in }
        )
        let listener = WebhookListener(configProvider: { fixedConfig }, service: service)
        let port = try listener.start(host: "127.0.0.1", requestedPort: 0)
        defer { listener.stop() }

        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/ping?wait=true")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("message=Disk%20low".utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 202)

        let summary = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let results = try #require(summary?["results"] as? [[String: Any]])
        #expect(results.count == 2)
        #expect(results.allSatisfy { $0["outcome"] as? String == "delivered" })

        let pushoverRequests = pushoverSink.requests
        let grokRequests = grokSink.requests
        #expect(pushoverRequests.count == 1)
        #expect(grokRequests.count == 1)

        let pushoverBody = String(data: pushoverRequests[0].body, encoding: .utf8)
        #expect(pushoverBody?.contains("token=test-token") == true)
        #expect(pushoverBody?.contains("user=test-user") == true)
        #expect(pushoverBody?.contains("message=Disk%20low") == true)
        #expect(pushoverRequests[0].headers["authorization"] == nil)

        let grokObject = try JSONSerialization.jsonObject(with: grokRequests[0].body) as? [String: String]
        #expect(grokObject?["message"] == "Disk low")
        #expect(grokRequests[0].headers["authorization"] == "Bearer test-wake-key")
        #expect(grokRequests[0].headers["content-type"]?.contains("application/json") == true)

        let entries = log.entries()
        #expect(entries.count == 2)
        let logText = try String(contentsOf: logURL, encoding: .utf8)
        #expect(!logText.contains("test-token"))
        #expect(!logText.contains("test-user"))
        #expect(!logText.contains("test-wake-key"))
        #expect(!logText.contains("Bearer "))
    }

    @Test func unknownPathAndMethodAreRejected() async throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = DeliveryLog(fileURL: directory.appendingPathComponent("deliveries.jsonl"))
        let service = DeliveryService(
            sender: MockSender(),
            secrets: MockSecrets(),
            log: log,
            sleep: { _ in }
        )
        let config = ConfigStore.sample()
        let listener = WebhookListener(configProvider: { config }, service: service)
        let port = try listener.start(host: "127.0.0.1", requestedPort: 0)
        defer { listener.stop() }

        let base = "http://127.0.0.1:\(port)"
        var notFound = URLRequest(url: URL(string: "\(base)/missing")!)
        notFound.httpMethod = "POST"
        notFound.httpBody = Data()
        let (_, missingResponse) = try await URLSession.shared.data(for: notFound)
        #expect((missingResponse as? HTTPURLResponse)?.statusCode == 404)

        var wrongMethod = URLRequest(url: URL(string: "\(base)/ping")!)
        wrongMethod.httpMethod = "DELETE"
        let (_, methodResponse) = try await URLSession.shared.data(for: wrongMethod)
        #expect((methodResponse as? HTTPURLResponse)?.statusCode == 405)

        #expect(log.entries().isEmpty)
    }
}
