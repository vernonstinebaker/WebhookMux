import Foundation
import Testing
@testable import WebhookMux

nonisolated enum MockSendError: Error, Sendable, Equatable {
    case transport
}

nonisolated final class MockSender: HTTPSending, @unchecked Sendable {
    private let lock = NSLock()
    private var script: [Result<HTTPResponse, MockSendError>]
    private var recorded: [URLRequest] = []

    init(_ script: [Result<HTTPResponse, MockSendError>] = []) {
        self.script = script
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        record(request)
        switch nextOutcome() {
        case .success(let response): return response
        case .failure(let error): throw error
        }
    }

    private func record(_ request: URLRequest) {
        lock.lock()
        recorded.append(request)
        lock.unlock()
    }

    private func nextOutcome() -> Result<HTTPResponse, MockSendError> {
        lock.lock()
        defer { lock.unlock() }
        if script.isEmpty {
            return .success(HTTPResponse(status: 200, body: Data()))
        }
        return script.removeFirst()
    }

    var calls: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

nonisolated final class DelayRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Double] = []

    func add(_ duration: Duration) {
        lock.lock()
        let seconds = Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1_000_000_000_000_000_000
        stored.append(seconds)
        lock.unlock()
    }

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

@Suite struct FanoutTests {
    private func tempLog(_ file: String = #function) throws -> (URL, DeliveryLog) {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxLog-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("\(file).jsonl")
        return (url, DeliveryLog(fileURL: url))
    }

    private func destination(retries: Int, enabled: Bool = true) -> Destination {
        Destination(
            name: "Test destination",
            enabled: enabled,
            url: "http://127.0.0.1:1/hook",
            method: "POST",
            contentType: "application/json",
            body: BodySpec(mode: .json, fields: ["message": .variable("MESSAGE")]),
            headers: ["X-Route": .literal("ping")],
            retries: retries
        )
    }

    private func incoming() -> IncomingPayload {
        IncomingPayload(fields: ["MESSAGE": "Disk low"], raw: Data(), contentType: "")
    }

    @Test func successfulDeliveryUsesOneAttemptAndRecordsLog() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender([.success(HTTPResponse(status: 200, body: Data()))])
        let delays = DelayRecorder()
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { delays.add($0) })

        let result = await service.deliver(
            destination: destination(retries: 2),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .delivered)
        #expect(result.attempts == 1)
        #expect(result.status == 200)
        #expect(delays.values.isEmpty)
        #expect(log.entries().count == 1)
        #expect(sender.calls.count == 1)
        #expect(sender.calls[0].value(forHTTPHeaderField: "X-Route") == "ping")
    }

    @Test func rateLimitIsRetriedWithBackoff() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender([
            .success(HTTPResponse(status: 429, body: Data())),
            .success(HTTPResponse(status: 200, body: Data())),
        ])
        let delays = DelayRecorder()
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { delays.add($0) })

        let result = await service.deliver(
            destination: destination(retries: 2),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .delivered)
        #expect(result.attempts == 2)
        #expect(delays.values.count == 1)
    }

    @Test func serverErrorsExhaustRetries() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender([
            .success(HTTPResponse(status: 500, body: Data())),
            .success(HTTPResponse(status: 503, body: Data())),
            .success(HTTPResponse(status: 500, body: Data())),
        ])
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { _ in })

        let result = await service.deliver(
            destination: destination(retries: 2),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .failed)
        #expect(result.attempts == 3)
        #expect(result.status == 500)
    }

    @Test func clientErrorsAreNotRetried() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender([.success(HTTPResponse(status: 401, body: Data()))])
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { _ in })

        let result = await service.deliver(
            destination: destination(retries: 3),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .failed)
        #expect(result.attempts == 1)
        #expect(sender.calls.count == 1)
    }

    @Test func transportErrorsAreRetried() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender([
            .failure(.transport),
            .success(HTTPResponse(status: 200, body: Data())),
        ])
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { _ in })

        let result = await service.deliver(
            destination: destination(retries: 2),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .delivered)
        #expect(result.attempts == 2)
        #expect(result.errorClass == nil)
    }

    @Test func backoffIsCappedAtOneSecond() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender(Array(repeating: .success(HTTPResponse(status: 500, body: Data())), count: 5))
        let delays = DelayRecorder()
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { delays.add($0) })

        let result = await service.deliver(
            destination: destination(retries: 4),
            incoming: incoming(),
            routeName: "Ping",
            deliveryID: "abc12345"
        )
        #expect(result.outcome == .failed)
        #expect(delays.values.count == 4)
        #expect(delays.values == [0.25, 1, 1, 1])
    }

    @Test func fanOutSkipsDisabledDestinations() async throws {
        let (_, log) = try tempLog()
        let sender = MockSender()
        let service = DeliveryService(sender: sender, secrets: MockSecrets(), log: log, sleep: { _ in })
        var config = ConfigStore.sample()
        config.routes[0].destinations[1].enabled = false

        let results = await fanOut(
            route: config.routes[0],
            incoming: incoming(),
            service: service,
            deliveryID: "abc12345"
        )
        #expect(results.count == 1)
        #expect(results[0].destination == "Pushover")
        #expect(sender.calls.count == 1)
    }

    @Test func deliveryLogCapsAt200Entries() throws {
        let (url, log) = try tempLog()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        for index in 0..<205 {
            log.append(DeliveryEntry(
                deliveryID: "id\(index)",
                route: "Ping",
                destination: "Test",
                durationMs: index,
                attempts: 1
            ))
        }
        let entries = log.entries()
        #expect(entries.count == DeliveryLog.cap)
        #expect(entries.first?.durationMs == 5)
        #expect(entries.last?.durationMs == 204)
    }

    @Test func deliveryLogContainsNoSecretsOrHeaders() throws {
        let (url, log) = try tempLog()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        log.append(DeliveryEntry(
            deliveryID: "abc12345",
            route: "Ping",
            destination: "Pushover",
            status: 200,
            durationMs: 12,
            attempts: 1,
            errorClass: DeliveryLog.errorClass(MockSendError.transport)
        ))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(!text.localizedCaseInsensitiveContains("http"))
        #expect(!text.localizedCaseInsensitiveContains("authorization"))
        #expect(!text.contains("s3cr3t"))
        #expect(text.contains("\"attempts\":1"))
    }

    @Test func errorClassRetainsOnlyTypeName() {
        let error = NSError(
            domain: "test",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Bearer s3cr3t at https://example.invalid"]
        )
        #expect(DeliveryLog.errorClass(error) == "NSError")
        #expect(DeliveryLog.errorClass(MockSendError.transport) == "MockSendError")
    }
}
