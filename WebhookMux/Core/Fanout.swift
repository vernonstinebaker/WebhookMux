import Foundation

nonisolated protocol HTTPSending: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPResponse
}

nonisolated struct URLSessionSender: HTTPSending {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ request: URLRequest) async throws -> HTTPResponse {
        let (data, response) = try await session.data(for: request)
        return HTTPResponse(
            status: (response as? HTTPURLResponse)?.statusCode ?? 0,
            body: data
        )
    }
}

nonisolated enum DeliveryOutcome: String, Codable, Sendable {
    case delivered
    case failed
}

nonisolated struct DeliveryResult: Sendable, Equatable {
    var destination: String
    var status: Int?
    var attempts: Int
    var outcome: DeliveryOutcome
    var errorClass: String?
}

nonisolated struct DeliveryService: Sendable {
    let sender: any HTTPSending
    let secrets: any SecretProviding
    let log: DeliveryLog
    let sleep: @Sendable (Duration) async -> Void

    init(
        sender: any HTTPSending,
        secrets: any SecretProviding,
        log: DeliveryLog,
        sleep: @Sendable @escaping (Duration) async -> Void = { duration in
            try? await Task.sleep(for: duration)
        }
    ) {
        self.sender = sender
        self.secrets = secrets
        self.log = log
        self.sleep = sleep
    }

    static func shouldRetry(status: Int) -> Bool {
        status == 429 || (500...599).contains(status)
    }

    /// 0.25s then 1s, capped at 1s for every later retry.
    static func backoff(forRetry index: Int) -> Duration {
        index <= 0 ? .milliseconds(250) : .seconds(1)
    }

    func deliver(
        destination: Destination,
        incoming: IncomingPayload,
        routeName: String,
        deliveryID: String
    ) async -> DeliveryResult {
        let started = Date()
        let body: (data: Data, contentType: String, warnings: [String])
        do {
            body = try buildBody(
                destination.body,
                variables: incoming.fields,
                secrets: secrets,
                incoming: incoming
            )
        } catch {
            return recordFailure(
                destination: destination,
                routeName: routeName,
                deliveryID: deliveryID,
                started: started,
                attempts: 0,
                errorClass: DeliveryLog.errorClass(error)
            )
        }

        guard let url = URL(string: destination.url) else {
            return recordFailure(
                destination: destination,
                routeName: routeName,
                deliveryID: deliveryID,
                started: started,
                attempts: 0,
                errorClass: "InvalidURL"
            )
        }

        let (headers, _) = resolveHeaders(
            destination.headers,
            variables: incoming.fields,
            secrets: secrets
        )
        var request = URLRequest(url: url)
        request.httpMethod = destination.method
        request.setValue(body.contentType, forHTTPHeaderField: "Content-Type")
        for name in headers.keys.sorted() {
            request.setValue(headers[name], forHTTPHeaderField: name)
        }
        request.httpBody = body.data

        let limit = max(0, destination.retries) + 1
        var status: Int?
        var errorClass: String?
        var lastAttempt = 0

        for attempt in 1...limit {
            lastAttempt = attempt
            do {
                let response = try await sender.send(request)
                status = response.status
                if (200..<300).contains(response.status) {
                    let result = DeliveryResult(
                        destination: destination.name,
                        status: status,
                        attempts: attempt,
                        outcome: .delivered,
                        errorClass: nil
                    )
                    log.append(DeliveryEntry(
                        deliveryID: deliveryID,
                        route: routeName,
                        destination: destination.name,
                        status: status,
                        durationMs: milliseconds(since: started),
                        attempts: attempt
                    ))
                    return result
                }
                if attempt == limit || !Self.shouldRetry(status: response.status) { break }
            } catch {
                errorClass = DeliveryLog.errorClass(error)
                if attempt == limit { break }
            }
            if attempt < limit {
                await sleep(Self.backoff(forRetry: attempt - 1))
            }
        }

        return recordFailure(
            destination: destination,
            routeName: routeName,
            deliveryID: deliveryID,
            started: started,
            attempts: lastAttempt,
            status: status,
            errorClass: errorClass
        )
    }

    private func recordFailure(
        destination: Destination,
        routeName: String,
        deliveryID: String,
        started: Date,
        attempts: Int,
        status: Int? = nil,
        errorClass: String? = nil
    ) -> DeliveryResult {
        log.append(DeliveryEntry(
            deliveryID: deliveryID,
            route: routeName,
            destination: destination.name,
            status: status,
            durationMs: milliseconds(since: started),
            attempts: attempts,
            errorClass: errorClass
        ))
        return DeliveryResult(
            destination: destination.name,
            status: status,
            attempts: attempts,
            outcome: .failed,
            errorClass: errorClass
        )
    }

    private func milliseconds(since start: Date) -> Int {
        Int(Date().timeIntervalSince(start) * 1000)
    }
}

nonisolated func fanOut(
    route: Route,
    incoming: IncomingPayload,
    service: DeliveryService,
    deliveryID: String
) async -> [DeliveryResult] {
    await withTaskGroup(of: DeliveryResult.self) { group in
        for destination in route.destinations where destination.enabled {
            group.addTask {
                await service.deliver(
                    destination: destination,
                    incoming: incoming,
                    routeName: route.name,
                    deliveryID: deliveryID
                )
            }
        }
        var results: [DeliveryResult] = []
        for await result in group { results.append(result) }
        return results.sorted { $0.destination < $1.destination }
    }
}
