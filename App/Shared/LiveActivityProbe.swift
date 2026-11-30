import Foundation

/// Spike #2 only: the widget records when it renders each update, so the app can measure
/// update latency from the background. Each render appends one JSON line to
/// `AppGroup/Spike/la-probe.jsonl`.
nonisolated enum LiveActivityProbe {
    static var url: URL? {
        AppGroup.spikeURL?.appending(path: "la-probe.jsonl")
    }

    nonisolated struct Record: Codable, Sendable {
        var seq: Int
        var renderedAt: Date
        var image: String?
        var imageLoaded: Bool
        var imagePixels: Int?
    }

    /// Called by the widget while it builds its view. Failures are ignored: it's a probe.
    static func record(_ record: Record) {
        guard let url else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        guard var data = try? encoder.encode(record) else { return }
        data.append(0x0A)
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(atPath: url.path, contents: nil,
                          attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    /// Every record so far, oldest first.
    static func readAll() -> [Record] {
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return text.split(separator: "\n").compactMap { try? decoder.decode(Record.self, from: Data($0.utf8)) }
    }

    static func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
