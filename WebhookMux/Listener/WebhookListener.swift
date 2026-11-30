import Foundation
import Network

nonisolated enum ListenerError: Error, Equatable {
    case invalidPort
    case notReady
}

/// Minimal loopback HTTP server backed by Network.framework. The same executable
/// runs this in `--listen` mode for launchd.
nonisolated final class WebhookListener: @unchecked Sendable {
    private let configProvider: @Sendable () -> MuxConfig
    private let service: DeliveryService
    private let queue = DispatchQueue(label: "local.vds.WebhookMux.listener", qos: .utility)
    private let lock = NSLock()
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: ConnectionHandler] = [:]

    init(
        configProvider: @escaping @Sendable () -> MuxConfig,
        service: DeliveryService
    ) {
        self.configProvider = configProvider
        self.service = service
    }

    var port: UInt16 { listener?.port?.rawValue ?? 0 }

    func start(host: String, requestedPort: UInt16) throws -> UInt16 {
        let parameters = NWParameters.tcp
        let nwListener: NWListener
        if requestedPort == 0 {
            nwListener = try NWListener(using: parameters)
        } else {
            guard let port = NWEndpoint.Port(rawValue: requestedPort) else {
                throw ListenerError.invalidPort
            }
            // Bind a literal loopback address by setting the local endpoint only;
            // passing both requiredLocalEndpoint and `on:` is rejected with EINVAL.
            if let address = ipAddress(for: host) {
                parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: address, port: port)
                nwListener = try NWListener(using: parameters)
            } else {
                nwListener = try NWListener(using: parameters, on: port)
            }
        }

        let ready = DispatchSemaphore(value: 0)
        nwListener.stateUpdateHandler = { state in
            switch state {
            case .ready, .failed, .cancelled: ready.signal()
            default: break
            }
        }
        nwListener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            let handler = ConnectionHandler(connection: connection) { [weak self] request in
                guard let self else {
                    return HTTPResponse(status: 503, body: Data(#"{"error":"unavailable"}"#.utf8))
                }
                return await self.handle(request)
            }
            handler.onFinish = { [weak self] in
                guard let self else { return }
                self.lock.lock()
                self.connections[ObjectIdentifier(handler)] = nil
                self.lock.unlock()
            }
            self.lock.lock()
            self.connections[ObjectIdentifier(handler)] = handler
            self.lock.unlock()
            handler.start()
        }

        nwListener.start(queue: queue)
        self.listener = nwListener
        guard ready.wait(timeout: .now() + 5) == .success,
              let boundPort = nwListener.port?.rawValue else {
            throw ListenerError.notReady
        }
        return boundPort
    }

    func stop() {
        listener?.cancel()
        listener = nil
        lock.lock()
        let current = Array(connections.values)
        connections.removeAll()
        lock.unlock()
        for handler in current { handler.close() }
    }

    private func ipAddress(for host: String) -> NWEndpoint.Host? {
        if let ipv4 = IPv4Address(host) { return .ipv4(ipv4) }
        if let ipv6 = IPv6Address(host) { return .ipv6(ipv6) }
        // A non-literal host is an explicit opt-in (e.g. a Tailscale name); let
        // Network.framework resolve and bind it.
        return nil
    }

    private func handle(_ request: HTTPRequest) async -> HTTPResponse {
        let config = configProvider()
        let incoming = parseIncomingBody(request)
        switch matchRoute(config, path: request.path, method: request.method) {
        case .notFound:
            return jsonResponse(404, ["error": "not found"])
        case .methodNotAllowed:
            return jsonResponse(405, ["error": "method not allowed"])
        case .matched(let route):
            let deliveryID = String(UUID().uuidString.prefix(8))
            let wantsWait = request.queryItems.contains {
                $0.name == "wait" && $0.value?.lowercased() == "true"
            }
            let service = self.service
            if wantsWait {
                // Test-only hook: never used by the real Ping webhook.
                let results = await fanOut(
                    route: route,
                    incoming: incoming,
                    service: service,
                    deliveryID: deliveryID
                )
                return jsonResponse(202, [
                    "deliveryId": deliveryID,
                    "results": results.map { result in
                        [
                            "destination": result.destination,
                            "status": result.status ?? 0,
                            "attempts": result.attempts,
                            "outcome": result.outcome.rawValue,
                        ] as [String: Any]
                    },
                ])
            }
            // Real path: acknowledge immediately, fan out in the background.
            Task {
                await fanOut(
                    route: route,
                    incoming: incoming,
                    service: service,
                    deliveryID: deliveryID
                )
            }
            return jsonResponse(202, ["deliveryId": deliveryID, "accepted": true])
        }
    }

    private func jsonResponse(_ status: Int, _ object: [String: Any]) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        return HTTPResponse(status: status, body: data)
    }

    private final class ConnectionHandler: @unchecked Sendable {
        private let connection: NWConnection
        private let onRequest: @Sendable (HTTPRequest) async -> HTTPResponse
        private let finishLock = NSLock()
        private var didFinish = false
        private var buffer = Data()
        var onFinish: (@Sendable () -> Void)?

        init(
            connection: NWConnection,
            onRequest: @escaping @Sendable (HTTPRequest) async -> HTTPResponse
        ) {
            self.connection = connection
            self.onRequest = onRequest
        }

        func start() {
            connection.start(queue: .global(qos: .default))
            receive()
        }

        func close() { finish() }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) {
                [weak self] data, _, isComplete, error in
                guard let self else { return }
                if let data { self.buffer.append(data) }
                if error != nil || isComplete {
                    self.finish()
                    return
                }
                do {
                    let request = try parseHTTPRequest(self.buffer)
                    self.buffer.removeAll(keepingCapacity: true)
                    Task { [weak self] in
                        guard let self else { return }
                        self.send(await self.onRequest(request))
                    }
                } catch HTTPParseError.incomplete {
                    self.receive()
                } catch {
                    self.send(HTTPResponse(
                        status: 400,
                        body: Data(#"{"error":"bad request"}"#.utf8)
                    ))
                }
            }
        }

        private func send(_ response: HTTPResponse) {
            let reason: String
            switch response.status {
            case 202: reason = "Accepted"
            case 400: reason = "Bad Request"
            case 404: reason = "Not Found"
            case 405: reason = "Method Not Allowed"
            default: reason = "OK"
            }
            let headerLines = [
                "HTTP/1.1 \(response.status) \(reason)",
                "Content-Type: \(response.contentType)",
                "Content-Length: \(response.body.count)",
                "Cache-Control: no-store",
                "Connection: close",
                "",
                "",
            ]
            var bytes = Data(headerLines.joined(separator: "\r\n").utf8)
            bytes.append(response.body)
            connection.send(content: bytes, completion: .contentProcessed { [weak self] _ in
                self?.finish()
            })
        }

        private func finish() {
            finishLock.lock()
            let first = !didFinish
            didFinish = true
            finishLock.unlock()
            guard first else { return }
            onFinish?()
            connection.cancel()
        }
    }
}
