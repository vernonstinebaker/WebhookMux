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

    /// Validation message for the open add/edit dialog. Nil after a successful save.
    private(set) var editError: String?

    private let configStore: ConfigStore
    private let secrets: any SecretProviding
    private let log: DeliveryLog
    private let agent = LaunchdAgent()

    var agentStatus: AgentStatus = .notLoaded
    var agentMessage: String = "No launchd job is installed or bootstrapped in this run."

    var configFileURL: URL { configStore.fileURL }

    /// Form body posted by Send Test Event. Matches Ping Uptime Monitor 3.0.0:
    /// `application/x-www-form-urlencoded` with a lowercase `message` field only.
    /// `resolveValue` is case-sensitive, so uppercase `MESSAGE` would arrive empty.
    static let testEventFormBody = "message=Test%20event"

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

    /// Validate a copy before touching the observed config. A failed edit leaves
    /// the current config intact so the dialog can stay open and show the error.
    @discardableResult
    private func apply(_ change: (inout MuxConfig) -> Void) -> Bool {
        var candidate = config
        change(&candidate)
        do {
            try ConfigStore.validate(candidate)
        } catch {
            let message = error.localizedDescription
            editError = message
            status = "Could not save: \(message)"
            return false
        }
        config = candidate
        let saved = save()
        editError = saved ? nil : "Could not write the configuration."
        return saved
    }

    // MARK: - Routes

    @discardableResult
    func upsertRoute(_ draft: RouteDraft) -> Bool {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let path = draft.path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !path.isEmpty, !draft.parsedMethods.isEmpty else {
            editError = "Name, path and at least one method are required."
            return false
        }

        var existingIndex: Int?
        if let originalID = draft.originalID {
            guard let index = config.routes.firstIndex(where: { $0.id == originalID }) else {
                editError = "This route no longer exists."
                return false
            }
            existingIndex = index
        }
        let destinations = existingIndex.map { config.routes[$0].destinations } ?? []
        let route = Route(
            name: name,
            path: path,
            methods: draft.parsedMethods,
            destinations: destinations
        )
        return apply { config in
            if let index = existingIndex {
                config.routes[index] = route
            } else {
                config.routes.append(route)
            }
        }
    }

    func removeRoute(id: String) {
        config.routes.removeAll { $0.id == id }
        save()
    }

    // MARK: - Destinations

    @discardableResult
    func upsertDestination(_ draft: DestinationDraft, to routeID: String) -> Bool {
        guard let routeIndex = config.routes.firstIndex(where: { $0.id == routeID }) else {
            editError = "This route no longer exists."
            return false
        }
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !url.isEmpty else {
            editError = "Name and URL are required."
            return false
        }

        var existingIndex: Int?
        if let originalID = draft.originalID {
            guard let index = config.routes[routeIndex].destinations.firstIndex(where: { $0.id == originalID }) else {
                editError = "This destination no longer exists."
                return false
            }
            existingIndex = index
        }
        let duplicate = config.routes[routeIndex].destinations.contains {
            $0.name == name && $0.id != draft.originalID
        }
        if duplicate {
            editError = "A destination named '\(name)' already exists in this route."
            return false
        }

        let existing = existingIndex.map { config.routes[routeIndex].destinations[$0] }
        let destination = Destination(
            name: name,
            enabled: draft.enabled,
            url: url,
            method: draft.method.trimmingCharacters(in: .whitespacesAndNewlines),
            contentType: draft.contentType.trimmingCharacters(in: .whitespacesAndNewlines),
            body: BodySpec(mode: draft.bodyMode, fields: existing?.body.fields ?? [:]),
            headers: existing?.headers ?? [:],
            retries: draft.retries
        )
        return apply { config in
            if let index = existingIndex {
                config.routes[routeIndex].destinations[index] = destination
            } else {
                config.routes[routeIndex].destinations.append(destination)
            }
        }
    }

    /// Flips a single destination's Enabled flag without disturbing other fields.
    @discardableResult
    func toggleDestinationEnabled(routeID: String, destinationID: String) -> Bool {
        guard let routeIndex = config.routes.firstIndex(where: { $0.id == routeID }),
              let destinationIndex = config.routes[routeIndex].destinations.firstIndex(
                  where: { $0.id == destinationID }
              ) else {
            editError = "This destination no longer exists."
            return false
        }
        return apply { config in
            config.routes[routeIndex].destinations[destinationIndex].enabled.toggle()
        }
    }

    func removeDestination(routeID: String, destinationID: String) {
        guard let routeIndex = config.routes.firstIndex(where: { $0.id == routeID }) else { return }
        config.routes[routeIndex].destinations.removeAll { $0.id == destinationID }
        save()
    }

    // MARK: - Body fields and headers

    @discardableResult
    func upsertEntry(
        _ draft: EntryDraft,
        container: EntryContainer,
        routeIndex: Int,
        destinationIndex: Int
    ) -> Bool {
        guard config.routes.indices.contains(routeIndex),
              config.routes[routeIndex].destinations.indices.contains(destinationIndex) else {
            editError = "This destination no longer exists."
            return false
        }
        let key = draft.key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            editError = "A \(container.itemName) name is required."
            return false
        }
        if case .secret = draft.kind, draft.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            editError = "An alias is required for a secret."
            return false
        }

        return apply { config in
            var destination = config.routes[routeIndex].destinations[destinationIndex]
            if let original = draft.originalKey, original != key {
                switch container {
                case .fields: destination.body.fields.removeValue(forKey: original)
                case .headers: destination.headers.removeValue(forKey: original)
                }
            }
            switch container {
            case .fields: destination.body.fields[key] = draft.spec
            case .headers: destination.headers[key] = draft.spec
            }
            config.routes[routeIndex].destinations[destinationIndex] = destination
        }
    }

    func removeEntry(
        key: String,
        container: EntryContainer,
        routeIndex: Int,
        destinationIndex: Int
    ) {
        guard config.routes.indices.contains(routeIndex),
              config.routes[routeIndex].destinations.indices.contains(destinationIndex) else { return }
        _ = apply { config in
            var destination = config.routes[routeIndex].destinations[destinationIndex]
            switch container {
            case .fields: destination.body.fields.removeValue(forKey: key)
            case .headers: destination.headers.removeValue(forKey: key)
            }
            config.routes[routeIndex].destinations[destinationIndex] = destination
        }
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
        request.httpBody = Data(Self.testEventFormBody.utf8)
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
