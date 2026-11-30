import Foundation

nonisolated enum LaunchdAgentError: Error, Equatable, LocalizedError {
    case commandFailed(String, Int32)
    case invalidTemplate
    case invalidPlist

    var errorDescription: String? {
        switch self {
        case .commandFailed(let output, let status):
            return "launchctl exited \(status): \(output)"
        case .invalidTemplate: return "Launchd plist template is unavailable."
        case .invalidPlist: return "Rendered launchd plist is invalid."
        }
    }
}

nonisolated enum AgentStatus: Equatable, Sendable, CustomStringConvertible {
    case notLoaded
    case loaded(pid: Int?)

    var description: String {
        switch self {
        case .notLoaded: return "Not loaded"
        case .loaded(let pid): return pid.map { "Loaded (pid \($0))" } ?? "Loaded"
        }
    }
}

/// All launchd work is user-domain: no sudo, no root-owned files.
nonisolated struct LaunchdAgent: Sendable {
    static let label = "local.vds.WebhookMux.listener"
    static let plistName = "\(label).plist"

    static func template() -> String {
        if let url = Bundle.main.url(forResource: label, withExtension: "plist"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return fallbackTemplate
    }

    func renderedPlist(executableURL: URL, configURL: URL, logDirectory: URL) throws -> String {
        var xml = Self.template()
        let stdout = logDirectory.appendingPathComponent("listener.stdout.log").path
        let stderr = logDirectory.appendingPathComponent("listener.stderr.log").path
        xml = xml.replacingOccurrences(of: "__EXECUTABLE__", with: xmlEscape(executableURL.path))
        xml = xml.replacingOccurrences(of: "__CONFIG__", with: xmlEscape(configURL.path))
        xml = xml.replacingOccurrences(of: "__STDOUT__", with: xmlEscape(stdout))
        xml = xml.replacingOccurrences(of: "__STDERR__", with: xmlEscape(stderr))
        guard xml.contains(Self.label), !xml.contains("__EXECUTABLE__") else {
            throw LaunchdAgentError.invalidTemplate
        }
        var format: PropertyListSerialization.PropertyListFormat = .xml
        let data = Data(xml.utf8)
        _ = try PropertyListSerialization.propertyList(from: data, format: &format)
        return xml
    }

    /// Writes the generated plist into a caller-chosen directory. Tests and this
    /// implementation run use a temporary directory; nothing is bootstrapped.
    @discardableResult
    func dryRunInstall(
        executableURL: URL,
        configURL: URL,
        logDirectory: URL,
        into directory: URL
    ) throws -> URL {
        let xml = try renderedPlist(
            executableURL: executableURL,
            configURL: configURL,
            logDirectory: logDirectory
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(Self.plistName)
        try Data(xml.utf8).write(to: destination, options: [.atomic])
        return destination
    }

    /// The permanent install location. Provided for the app's future use; this
    /// implementation run never writes here.
    func installDestinationURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent(Self.plistName)
    }

    // MARK: - Command construction (testable without executing)

    static func bootstrapCommand(plistURL: URL, uid: uid_t = getuid()) -> [String] {
        ["launchctl", "bootstrap", "gui/\(uid)", plistURL.path]
    }

    static func bootoutCommand(uid: uid_t = getuid()) -> [String] {
        ["launchctl", "bootout", "gui/\(uid)/\(label)"]
    }

    static func kickstartCommand(uid: uid_t = getuid()) -> [String] {
        ["launchctl", "kickstart", "-k", "gui/\(uid)/\(label)"]
    }

    static func printCommand(uid: uid_t = getuid()) -> [String] {
        ["launchctl", "print", "gui/\(uid)/\(label)"]
    }

    static func parsePID(_ output: String) -> Int? {
        guard let marker = output.range(of: "pid = ") else { return nil }
        let digits = output[marker.upperBound...].prefix(while: { $0.isNumber })
        return Int(digits)
    }

    static func status(from output: String) -> AgentStatus {
        .loaded(pid: parsePID(output))
    }

    // MARK: - Execution

    @discardableResult
    func run(_ arguments: [String]) throws -> String {
        guard let executable = arguments.first else { return "" }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/\(executable)")
        process.arguments = Array(arguments.dropFirst())
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let output = String(data: data, encoding: .utf8) ?? ""
        if process.terminationStatus != 0 {
            throw LaunchdAgentError.commandFailed(
                output.trimmingCharacters(in: .whitespacesAndNewlines),
                process.terminationStatus
            )
        }
        return output
    }

    /// Read-only status query. Never writes or bootstraps anything.
    func status(uid: uid_t = getuid()) -> AgentStatus {
        do {
            return Self.status(from: try run(Self.printCommand(uid: uid)))
        } catch {
            return .notLoaded
        }
    }

    func start(plistURL: URL, uid: uid_t = getuid()) throws -> String {
        try run(Self.bootstrapCommand(plistURL: plistURL, uid: uid))
    }

    func stop(uid: uid_t = getuid()) throws -> String {
        try run(Self.bootoutCommand(uid: uid))
    }

    func restart(uid: uid_t = getuid()) throws -> String {
        try run(Self.kickstartCommand(uid: uid))
    }

    private func xmlEscape(_ value: String) -> String {
        var text = value
        for (character, replacement) in [
            ("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"),
            ("\"", "&quot;"), ("'", "&apos;"),
        ] {
            text = text.replacingOccurrences(of: character, with: replacement)
        }
        return text
    }

    private static let fallbackTemplate = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    \t<key>Label</key>
    \t<string>local.vds.WebhookMux.listener</string>
    \t<key>ProgramArguments</key>
    \t<array>
    \t\t<string>__EXECUTABLE__</string>
    \t\t<string>--listen</string>
    \t\t<string>--config</string>
    \t\t<string>__CONFIG__</string>
    \t</array>
    \t<key>RunAtLoad</key>
    \t<true/>
    \t<key>KeepAlive</key>
    \t<true/>
    \t<key>StandardOutPath</key>
    \t<string>__STDOUT__</string>
    \t<key>StandardErrorPath</key>
    \t<string>__STDERR__</string>
    </dict>
    </plist>
    """
}
