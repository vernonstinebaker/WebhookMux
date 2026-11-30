import Foundation

/// Deliberately narrow: no URL, header, body or secret value can be stored here.
nonisolated struct DeliveryEntry: Codable, Sendable, Equatable {
    var timestamp: String
    var deliveryID: String
    var route: String
    var destination: String
    var status: Int?
    var durationMs: Int
    var attempts: Int
    var errorClass: String?

    init(
        deliveryID: String,
        route: String,
        destination: String,
        status: Int? = nil,
        durationMs: Int,
        attempts: Int,
        errorClass: String? = nil,
        date: Date = Date()
    ) {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        self.timestamp = formatter.string(from: date)
        self.deliveryID = deliveryID
        self.route = route
        self.destination = destination
        self.status = status
        self.durationMs = durationMs
        self.attempts = attempts
        self.errorClass = errorClass
    }
}

/// Capped JSONL ring in Application Support. Writes are atomic and the ring is
/// trimmed to the most recent 200 entries on every append.
nonisolated final class DeliveryLog: @unchecked Sendable {
    static let cap = 200

    let fileURL: URL
    private let lock = NSLock()

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    static func applicationSupportURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base
            .appendingPathComponent("WebhookMux", isDirectory: true)
            .appendingPathComponent("deliveries.jsonl")
    }

    /// Only the error's type name is retained — never its description, which may
    /// contain a URL or token.
    static func errorClass(_ error: Error) -> String {
        let reflected = String(reflecting: type(of: error))
        return reflected.split(separator: ".").last.map(String.init) ?? "Error"
    }

    func append(_ entry: DeliveryEntry) {
        lock.lock()
        defer { lock.unlock() }
        var current = readUnlocked()
        current.append(entry)
        if current.count > Self.cap {
            current = Array(current.suffix(Self.cap))
        }
        writeUnlocked(current)
    }

    func entries() -> [DeliveryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return readUnlocked()
    }

    private func readUnlocked() -> [DeliveryEntry] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            try? JSONDecoder().decode(DeliveryEntry.self, from: Data(line.utf8))
        }
    }

    private func writeUnlocked(_ entries: [DeliveryEntry]) {
        let encoder = JSONEncoder()
        let lines = entries.compactMap { try? encoder.encode($0) }
        var data = Data()
        for line in lines {
            data.append(line)
            data.append(0x0A)
        }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tempURL = directory.appendingPathComponent("deliveries.\(UUID().uuidString).tmp")
        var moved = false
        defer { if !moved { try? FileManager.default.removeItem(at: tempURL) } }
        guard (try? data.write(to: tempURL, options: [.atomic])) != nil else { return }
        if (try? FileManager.default.replaceItemAt(fileURL, withItemAt: tempURL)) != nil {
            moved = true
        }
    }
}
