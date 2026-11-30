import Foundation
import Observation
import StudyLog
import UIKit

/// Writes `Documents/Spike/spike.jsonl`: one line per spike event, `t, ms, ev, check, …`,
/// and keeps the latest result of each check for the Diagnostics list.
@Observable
final class SpikeLog {
    let folder: URL
    var fileURL: URL { folder.appending(path: "spike.jsonl") }

    private(set) var lineCount = 0
    private(set) var lastResults: [SpikeCheck: String] = [:]
    private(set) var openError: String?

    @ObservationIgnored private var writer: JSONLWriter?
    @ObservationIgnored private let clock = LegClock()

    init() {
        folder = URL.documentsDirectory.appending(path: "Spike", directoryHint: .isDirectory)
        loadPreviousResults()
    }

    /// Logs one event for a check.
    func log(_ check: SpikeCheck?, _ ev: String, _ fields: [(String, JSONValue)] = []) {
        guard let writer = openWriter() else { return }
        let (t, ms) = clock.stamp()
        let line = LogLine(t: t, ms: ms, ev: ev)
            .appending("check", .string(check?.logID ?? "general"))
            .appending(fields)
        writer.append(line)
        lineCount += 1
    }

    /// Logs a check's result. `summary` is the one line shown in the Diagnostics list.
    func result(_ check: SpikeCheck, summary: String, _ fields: [(String, JSONValue)] = []) {
        log(check, "result", [("summary", .string(summary))] + fields)
        lastResults[check] = summary
    }

    func note(_ text: String, check: SpikeCheck? = nil) {
        log(check, "note", [("text", .string(text))])
    }

    /// The writer's own count of failed writes, e.g. while the phone is locked.
    var writeStats: (lines: Int, failures: Int, lastError: String?)? {
        writer?.stats
    }

    /// Every file under the spike folder, for the share sheet.
    func shareableFiles() -> [URL] {
        writer?.flush()
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        return enumerator.compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
            .sorted { $0.path < $1.path }
    }

    /// Makes a subfolder of the spike folder, with the same file protection as the logs.
    func subfolder(_ name: String) -> URL {
        let url = folder.appending(path: name, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return url
    }

    private func openWriter() -> JSONLWriter? {
        if let writer { return writer }
        do {
            let w = try JSONLWriter(url: fileURL)
            writer = w
            let (t, ms) = clock.stamp()
            w.append(LogLine(t: t, ms: ms, ev: "launch").appending([
                ("check", "general"),
                ("app", .string(DeviceInfo.appVersion)),
                ("system", .string(DeviceInfo.systemVersion)),
                ("device", .string(DeviceInfo.model)),
                ("simulator", .bool(DeviceInfo.isSimulator)),
            ]))
            lineCount += 1
            return w
        } catch {
            openError = String(describing: error)
            return nil
        }
    }

    /// Reads the last `result` line of each check from earlier runs.
    private func loadPreviousResults() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        var count = 0
        for line in text.split(separator: "\n") {
            count += 1
            guard line.contains(#""ev":"result""#),
                  let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let id = obj["check"] as? String, let summary = obj["summary"] as? String,
                  let check = SpikeCheck.allCases.first(where: { $0.logID == id }) else { continue }
            lastResults[check] = summary
        }
        lineCount = count
    }
}

extension UIApplication.State {
    var logName: String {
        switch self {
        case .active: "active"
        case .inactive: "inactive"
        case .background: "background"
        @unknown default: "unknown"
        }
    }
}
