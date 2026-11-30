import Foundation

/// Version values injected into Info.plist by the `Inject Git Version` build phase.
/// Nothing here hardcodes a version: values always come from the bundle.
struct AppVersion: Sendable, Equatable {
    let marketing: String
    let build: String
    let commit: String

    init(marketing: String, build: String, commit: String) {
        self.marketing = marketing
        self.build = build
        self.commit = commit
    }

    init(info: [String: Any]) {
        self.marketing = info["CFBundleShortVersionString"] as? String ?? "0.0.0"
        self.build = info["CFBundleVersion"] as? String ?? "0"
        self.commit = info["GitCommit"] as? String ?? "unknown"
    }

    static var current: AppVersion {
        AppVersion(info: Bundle.main.infoDictionary ?? [:])
    }

    var display: String { "\(marketing) (\(build), \(commit))" }
}
