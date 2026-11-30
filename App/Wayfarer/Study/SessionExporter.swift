import Foundation
import StudyLog

/// The session export (spec §7): the session folder, zipped for the share sheet, plus the checks
/// AT9 asks for, run on the exported files themselves.
enum SessionExporter {
    /// Zips the folder with `NSFileCoordinator(.forUploading)`, the system's own zip, and returns
    /// a copy in the temporary folder named after the session.
    static func zip(folder: URL) throws -> URL {
        var result: Result<URL, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &coordinationError) { zipURL in
            let target = FileManager.default.temporaryDirectory.appending(path: "\(folder.lastPathComponent).zip")
            try? FileManager.default.removeItem(at: target)
            result = Result { try FileManager.default.copyItem(at: zipURL, to: target); return target }
        }
        if let coordinationError { throw coordinationError }
        return try result.get()
    }

    struct Check: Equatable {
        var legsLogged = 0
        var lines = 0
        var problems: [String] = []
        var ok: Bool { problems.isEmpty }
        var summary: String {
            ok ? "OK: \(legsLogged) legs, \(lines) lines" : "\(problems.count) problems: \(problems.prefix(3).joined(separator: "; "))"
        }
    }

    private static let head = try! NSRegularExpression(pattern: #"^\{"t":"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z","ms":(\d+),"ev":"[a-z_]+","leg":"([^"]+)"[,}]"#)

    /// AT9: every line parses with `t, ms, ev, leg` first and `ms` never going back, the pack hash
    /// matches, and the legs match the run sheet.
    static func check(folder: URL, packSHA: String) -> Check {
        var check = Check()
        let session: SessionRecord
        do {
            session = try SessionRecord.decoder.decode(SessionRecord.self, from: Data(contentsOf: folder.appending(path: "session.json")))
        } catch {
            check.problems.append("session.json: \(error.localizedDescription)")
            return check
        }
        if session.packSHA256 != packSHA { check.problems.append("pack hash differs from the installed pack") }
        if session.legs.map(\.name) != RunSheet.legs(for: session.sequence).map(\.name) {
            check.problems.append("legs differ from the run sheet")
        }
        for leg in session.legs where leg.start != nil {
            guard let text = try? String(contentsOf: folder.appending(path: leg.file), encoding: .utf8) else {
                check.problems.append("\(leg.file) missing")
                continue
            }
            check.legsLogged += 1
            var lastMs: Int64 = -1
            for line in text.split(separator: "\n") {
                check.lines += 1
                let s = String(line)
                guard (try? JSONSerialization.jsonObject(with: Data(s.utf8))) != nil,
                      let match = head.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                      let msRange = Range(match.range(at: 1), in: s), let legRange = Range(match.range(at: 2), in: s) else {
                    check.problems.append("\(leg.file) line \(check.lines): not a log line")
                    continue
                }
                let ms = Int64(s[msRange]) ?? -1
                if ms < lastMs { check.problems.append("\(leg.file): ms goes back at \(ms)") }
                if s[legRange] != leg.name { check.problems.append("\(leg.file): line for leg \(s[legRange])") }
                lastMs = ms
            }
        }
        return check
    }
}
