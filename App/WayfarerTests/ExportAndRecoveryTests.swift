import Foundation
import SitePack
import StudyLog
import Testing
@testable import Wayfarer

/// AT9 on the app's own exporter, and recovery after a relaunch (spec §7 Export, §8 Recovery).
@MainActor
struct ExportAndRecoveryTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "export-\(UUID().uuidString)")

    func session(_ store: SessionStore) throws -> SessionRecord {
        var s = SessionRecord(participant: "P03", sequence: .s3, site: "oslo-dev", packSHA256: "sha-1", appBuild: "0.1.0 (1)",
                              iosVersion: "iOS 27.2", device: "test", settings: .object(["snap_m": .number(20)]), created: Date())
        // Two legs walked.
        for leg in s.legs.prefix(2) {
            let url = store.folder(for: s.id).appending(path: leg.file)
            let recorder = try LegRecorder(leg: leg.name, url: url, gpsLoss_s: 15, accuracyMax_m: 25)
            recorder.log(.legStart(participant: "P03", sequence: "S3", app: leg.app.rawValue, route: leg.route, dir: leg.dir, sim: false))
            recorder.log(.syncFlash)
            recorder.record(Fix(t: Date(), ms: recorder.stamp().ms, lat: 59.9, lon: 10.7, acc: 5))
            recorder.end(reason: "arrived", assisted: false)
            s.update(leg.name) { $0.start = Date(); $0.end = Date() }
        }
        try store.save(s)
        return s
    }

    @Test func exportZipsTheFolderAndPassesTheCheck() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let s = try session(store)
        let folder = store.folder(for: s.id)

        let check = SessionExporter.check(folder: folder, packSHA: "sha-1")
        #expect(check.ok, "\(check.problems)")
        #expect(check.legsLogged == 2)

        // The zip holds session.json and the two legs, readable as written.
        let zip = try SessionExporter.zip(folder: folder)
        #expect(zip.lastPathComponent == "\(s.id).zip")
        let files = try ZipReader.files(in: Data(contentsOf: zip))
        #expect(Set(files.keys) == ["session.json", "practice-wayfarer.jsonl", "practice-gmaps.jsonl"])
        #expect(files["session.json"] == (try Data(contentsOf: folder.appending(path: "session.json"))))
    }

    @Test func checkCatchesAWrongHashABadLineAndMsGoingBack() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SessionStore(root: root)
        let s = try session(store)
        let folder = store.folder(for: s.id)
        #expect(!SessionExporter.check(folder: folder, packSHA: "other").ok)

        let file = folder.appending(path: "practice-wayfarer.jsonl")
        var text = try String(contentsOf: file, encoding: .utf8)
        text += #"{"t":"2026-12-01T10:12:04.120Z","ms":5000,"ev":"loc","leg":"practice-wayfarer"}"# + "\n"
            + #"{"t":"2026-12-01T10:12:04.120Z","ms":100,"ev":"loc","leg":"practice-wayfarer"}"# + "\n" + "not json\n"
        try text.write(to: file, atomically: true, encoding: .utf8)
        let check = SessionExporter.check(folder: folder, packSHA: "sha-1")
        #expect(check.problems.contains { $0.contains("ms goes back") })
        #expect(check.problems.contains { $0.contains("not a log line") })
    }

    @Test func anInterruptedLegResumesInTheSameFile() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let packs = PackStore(root: root.appending(path: "Packs"))
        let item = try packs.installBundled("oslo-dev")
        let store = SessionStore(root: root)
        var s = SessionRecord(participant: "P01", sequence: .s1, site: "oslo-dev", packSHA256: item.sha256, appBuild: "t",
                              iosVersion: "t", device: "t", settings: .null, created: Date())
        // The app was killed 40 s into practice-wayfarer, after DP1.
        s.update("practice-wayfarer") { $0.start = Date().addingTimeInterval(-40); $0.navPath = "main"; $0.navPassed = ["DP1"] }
        s.activeLeg = "practice-wayfarer"
        try store.save(s)
        let url = try #require(store.logURL(session: s, leg: "practice-wayfarer"))
        let first = try LegRecorder(leg: "practice-wayfarer", url: url, gpsLoss_s: 15, accuracyMax_m: 25)
        first.log(.syncFlash)
        first.close()

        let study = StudyModel(packs: packs, sessions: store)
        study.resumeInterruptedLeg()
        let runner = try #require(study.runner)
        #expect(runner.name == "practice-wayfarer")
        #expect(runner.nav?.passed == ["DP1"], "passes come back without being logged again")
        study.endLeg(reason: "stopped")

        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.first?.contains("\"sync_flash\"") == true)
        let restart = try #require(lines.first { $0.contains("\"app_restart\"") })
        // ms continues from the leg's start, about 40 s in.
        let ms = try #require((try JSONSerialization.jsonObject(with: Data(restart.utf8)) as? [String: Any])?["ms"] as? Int)
        #expect(ms >= 39_000 && ms < 60_000)
        #expect(!lines.contains { $0.contains("\"dp_pass\"") })
        let saved = try store.load(s.id)
        #expect(saved.leg("practice-wayfarer")?.restarts == 1)
        #expect(saved.leg("practice-wayfarer")?.isDone == true)
        #expect(saved.activeLeg == nil)
    }
}
