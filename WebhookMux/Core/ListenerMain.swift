import Foundation

nonisolated enum ListenerMain {
    static func run(arguments: [String]) async {
        var configURL = ConfigStore.applicationSupportURL()
        if let index = arguments.firstIndex(of: "--config"), arguments.count > index + 1 {
            configURL = URL(fileURLWithPath: arguments[index + 1])
        }
        var logURL = DeliveryLog.applicationSupportURL()
        if let index = arguments.firstIndex(of: "--log"), arguments.count > index + 1 {
            logURL = URL(fileURLWithPath: arguments[index + 1])
        }
        let store = ConfigStore(fileURL: configURL)
        let initial = (try? store.load()) ?? ConfigStore.sample()
        let log = DeliveryLog(fileURL: logURL)
        let service = DeliveryService(
            sender: URLSessionSender(),
            secrets: KeychainSecrets(),
            log: log
        )
        let listener = WebhookListener(
            configProvider: { (try? store.load()) ?? ConfigStore.sample() },
            service: service
        )
        do {
            let boundPort = try listener.start(
                host: initial.listen.host,
                requestedPort: UInt16(initial.listen.port)
            )
            FileHandle.standardError.write(Data(
                "WebhookMux listener ready on \(initial.listen.host):\(boundPort)\n".utf8
            ))
            // Park until launchd stops the process.
            while true {
                try? await Task.sleep(for: .seconds(3600))
            }
        } catch {
            FileHandle.standardError.write(Data(
                "WebhookMux listener failed: \(error)\n".utf8
            ))
            exit(1)
        }
    }
}
