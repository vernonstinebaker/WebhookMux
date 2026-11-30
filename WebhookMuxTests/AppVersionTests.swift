import Testing
@testable import WebhookMux

@Suite struct AppVersionTests {
    @Test func formatsAllThreeVersionValues() {
        let version = AppVersion(marketing: "2026.11.30", build: "2026113003", commit: "a1b2c3d")
        #expect(version.display == "2026.11.30 (2026113003, a1b2c3d)")
    }

    @Test func readsInjectedInfoDictionaryValues() {
        let info: [String: Any] = [
            "CFBundleShortVersionString": "2026.1.5",
            "CFBundleVersion": "2026010502",
            "GitCommit": "0f9a1b2",
        ]
        #expect(AppVersion(info: info).display == "2026.1.5 (2026010502, 0f9a1b2)")
    }

    @Test func fallsBackWhenGitCommitKeyIsMissing() {
        let info: [String: Any] = [
            "CFBundleShortVersionString": "2026.11.30",
            "CFBundleVersion": "2026113001",
        ]
        #expect(AppVersion(info: info).commit == "unknown")
    }
}
