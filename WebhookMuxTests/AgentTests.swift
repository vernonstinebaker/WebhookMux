import Foundation
import Testing
@testable import WebhookMux

@Suite struct AgentTests {
    private func tempDirectory() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("WebhookMuxAgent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func renderedPlistHasRequiredKeysAndArguments() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let agent = LaunchdAgent()
        let xml = try agent.renderedPlist(
            executableURL: URL(fileURLWithPath: "/Applications/WebhookMux.app/Contents/MacOS/WebhookMux"),
            configURL: URL(fileURLWithPath: "/Users/user/Library/Application Support/WebhookMux/config.json"),
            logDirectory: directory
        )
        let plist = try PropertyListSerialization.propertyList(
            from: Data(xml.utf8), format: nil
        ) as? [String: Any]
        let values = try #require(plist)

        #expect(values["Label"] as? String == LaunchdAgent.label)
        #expect(values["RunAtLoad"] as? Bool == true)
        #expect(values["KeepAlive"] as? Bool == true)
        let arguments = try #require(values["ProgramArguments"] as? [String])
        #expect(arguments.contains("--listen"))
        #expect(arguments.contains("--config"))
        #expect(arguments.contains { $0.hasSuffix("WebhookMux") })
        #expect(arguments.contains { $0.contains("config.json") })
        #expect((values["StandardErrorPath"] as? String)?.hasSuffix("listener.stderr.log") == true)
    }

    @Test func dryRunInstallWritesOnlyToChosenDirectory() throws {
        let directory = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("dry-run", isDirectory: true)
        let agent = LaunchdAgent()
        let liveURL = agent.installDestinationURL()
        let liveExistsBefore = FileManager.default.fileExists(atPath: liveURL.path)
        let liveAttrsBefore = try? FileManager.default.attributesOfItem(atPath: liveURL.path)
        let liveDataBefore = liveExistsBefore ? try Data(contentsOf: liveURL) : nil

        let written = try agent.dryRunInstall(
            executableURL: URL(fileURLWithPath: "/tmp/WebhookMux"),
            configURL: URL(fileURLWithPath: "/tmp/config.json"),
            logDirectory: directory,
            into: target
        )
        #expect(written.lastPathComponent == LaunchdAgent.plistName)
        #expect(written.path.hasPrefix(target.path))
        #expect(written.path != liveURL.path)
        #expect(FileManager.default.fileExists(atPath: written.path))

        // The live LaunchAgents plist may already exist from the permanent
        // listener install; dry-run must not create or modify it.
        #expect(FileManager.default.fileExists(atPath: liveURL.path) == liveExistsBefore)
        if liveExistsBefore {
            let liveAttrsAfter = try FileManager.default.attributesOfItem(atPath: liveURL.path)
            #expect(liveAttrsAfter[.modificationDate] as? Date == liveAttrsBefore?[.modificationDate] as? Date)
            #expect(try Data(contentsOf: liveURL) == liveDataBefore)
        }
    }

    @Test func commandBuildersUseUserDomain() {
        let plist = URL(fileURLWithPath: "/tmp/\(LaunchdAgent.plistName)")
        #expect(LaunchdAgent.bootstrapCommand(plistURL: plist, uid: 501) == ["launchctl", "bootstrap", "gui/501", plist.path])
        #expect(LaunchdAgent.bootoutCommand(uid: 501) == ["launchctl", "bootout", "gui/501/\(LaunchdAgent.label)"])
        #expect(LaunchdAgent.kickstartCommand(uid: 501) == ["launchctl", "kickstart", "-k", "gui/501/\(LaunchdAgent.label)"])
        #expect(LaunchdAgent.printCommand(uid: 501) == ["launchctl", "print", "gui/501/\(LaunchdAgent.label)"])
    }

    @Test func statusParsingReadsPid() {
        #expect(LaunchdAgent.parsePID("\tpid = 4242\n") == 4242)
        #expect(LaunchdAgent.parsePID("no pid here") == nil)
        #expect(LaunchdAgent.status(from: "state = running\n\tpid = 77\n") == .loaded(pid: 77))
        #expect(LaunchdAgent.status(from: "could not find service") == .loaded(pid: nil))
    }
}
