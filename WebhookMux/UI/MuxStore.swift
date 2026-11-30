import Foundation
import Observation

/// Single observable model for the management window. Config, aliases and the log
/// are loaded from disk; secret values are only ever passed to the provider.
@MainActor
@Observable
final class MuxStore {
    var config: MuxConfig
    private(set) var aliases: [String] = []
    private(set) var logEntries: [DeliveryEntry] = []
    var status: String = "Ready"

    private let configStore: ConfigStore
    private let secrets: any SecretProviding
    private let log: DeliveryLog
    private let agent = LaunchdAgent()

    var agentStatus: AgentStatus = .notLoaded
    var agentMessage: String = "No launchd job is installed or bootstrapped in this run."

    var configFileURL: URL { configStore.fileURL }

    init(
        configURL: URL = ConfigStore.applicationSupportURL(),
        secrets: any SecretProviding = KeychainSecrets(),
        logFileURL: URL = DeliveryLog.applicationSupportURL()
    ) {
        self.configStore = ConfigStore(fileURL: configURL)
        self.secrets = secrets
        self.log = DeliveryLog(fileURL: logFileURL)
        self.config = (try? self.configStore.load()) ?? ConfigStore.sample()
        self.aliases = self.secrets.aliases.sorted()
        self.logEntries = self.log.entries()
    }

    // MARK: - Config

    func load() {
        config = (try? configStore.load()) ?? ConfigStore.sample()
        status = "Configuration loaded"
    }

    @discardableResult
    func save() -> Bool {
        do {
            try configStore.save(config)
            status = "Configuration saved"
            return true
        } catch {
            status = "Could not save: \(error.localizedDescription)"
            return false
        }
    }

    func addRoute() {
        let number = config.routes.count + 1
        config.routes.append(Route(
            name: "Route \(number)",
            path: "/route-\(number)",
            methods: ["POST"],
            destinations: []
        ))
        save()
    }

    func removeRoute(id: String) {
        config.routes.removeAll { $0.id == id }
        save()
    }

    func addDestination(to routeID: String) {
        guard let index = config.routes.firstIndex(where: { $0.id == routeID }) else { return }
        let number = config.routes[index].destinations.count + 1
        config.routes[index].destinations.append(Destination(
            name: "Destination \(number)",
            enabled: true,
            url: "http://127.0.0.1:8789/hook",
            method: "POST",
            contentType: "application/json",
            body: BodySpec(mode: .json, fields: [:]),
            headers: [:],
            retries: 2
        ))
        save()
    }

    func removeDestination(routeID: String, destinationID: String) {
        guard let routeIndex = config.routes.firstIndex(where: { $0.id == routeID }) else { return }
        config.routes[routeIndex].destinations.removeAll { $0.id == destinationID }
        save()
    }

    // MARK: - Secrets

    /// - Returns: `true` when the value was stored; the dialog stays open on failure.
    @discardableResult
    func setSecret(_ value: String, alias: String) -> Bool {
        do {
            try secrets.setValue(value, for: alias)
            aliases = secrets.aliases.sorted()
            status = "Secret set for \(alias)"
            return true
        } catch {
            status = "Could not set secret: \(error.localizedDescription)"
            return false
        }
    }

    func deleteSecret(alias: String) {
        do {
            try secrets.deleteValue(for: alias)
            aliases = secrets.aliases.sorted()
            status = "Secret deleted for \(alias)"
        } catch {
            status = "Could not delete secret: \(error.localizedDescription)"
        }
    }

    // MARK: - Agent (dry-run only in this implementation run)

    func refreshAgentStatus() {
        agentStatus = agent.status()
        agentMessage = "\(agentStatus.description). Read-only query; nothing was bootstrapped."
    }

    func dryRunInstallAgent() {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxDryRun-\(UUID().uuidString)", isDirectory: true)
        let executable = Bundle.main.executableURL
            ?? URL(fileURLWithPath: "/Applications/WebhookMux.app/Contents/MacOS/WebhookMux")
        do {
            let written = try agent.dryRunInstall(
                executableURL: executable,
                configURL: configFileURL,
                logDirectory: configFileURL.deletingLastPathComponent(),
                into: directory
            )
            agentMessage = "Dry-run plist: \(written.path). Not installed or bootstrapped."
        } catch {
            agentMessage = "Dry-run failed: \(error.localizedDescription)"
        }
    }

    func agentCommandPreview() -> [String] {
        let plist = agent.installDestinationURL()
        return [
            LaunchdAgent.bootstrapCommand(plistURL: plist).joined(separator: " "),
            LaunchdAgent.bootoutCommand().joined(separator: " "),
            LaunchdAgent.kickstartCommand().joined(separator: " "),
        ]
    }

    // MARK: - Verification and log

    func refreshLog() {
        logEntries = log.entries()
    }

    func sendTestEvent(for routeID: String) async {
        guard let route = config.routes.first(where: { $0.id == routeID }) else { return }
        guard let url = URL(string: "http://\(config.listen.host):\(config.listen.port)\(route.path)?wait=true") else {
            status = "Invalid listener URL"
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = route.methods.first ?? "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(
            "MESSAGE=Test%20event&NAME=WebhookMux&URL=https%3A%2F%2Fexample.invalid&STATUS=ok".utf8
        )
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            status = "Test event: HTTP \(code) (\(data.count) bytes)"
        } catch {
            status = "Test event failed: \(error.localizedDescription)"
        }
        refreshLog()
    }
}
