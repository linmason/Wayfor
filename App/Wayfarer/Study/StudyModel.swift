import Foundation
import NavEngine
import Observation
import Replay
import SitePack
import StudyLog

/// Everything researcher mode works with: packs, their base map and images, the session and the
/// leg in progress (spec §8).
@Observable
final class StudyModel {
    let packs: PackStore
    /// Where every picture of the ground comes from, and how it falls back (`SnapshotChain`).
    let snapshots = SnapshotChain()
    let images: JunctionImageStore
    /// The overview's imagery, one picture per stage, taken when needed and cached (`StageImagery`).
    let stageImagery: StageImagery
    /// Compass mode's turn pictures, shown as discs on its inner ring (`RingShots`). Each is about
    /// a screen of pixels; up to four discs can be on the ring, with the next turn's to come.
    let ringImagery: StageImagery
    let baseMap = BaseMapPreparer()
    let sessions: SessionStore

    /// The session being run.
    private(set) var session: SessionRecord?
    /// The leg in progress, session or simulated. Participant mode shows while it is set.
    private(set) var runner: LegRunner?
    /// The participant views of a Wayfarer leg in progress (spec §4).
    private(set) var participant: ParticipantModel?
    private(set) var lastError: String?

    init(packs: PackStore = PackStore(), sessions: SessionStore = SessionStore(root: URL.documentsDirectory)) {
        images = JunctionImageStore(snapshots: snapshots)
        stageImagery = StageImagery(snapshots: snapshots)
        ringImagery = StageImagery(snapshots: snapshots, folder: "Rings", keep: 5)
        self.packs = packs
        self.sessions = sessions
        session = sessions.all().first { !$0.isComplete }
    }

    /// Why a session can't start with this pack yet; empty when it can.
    func blockers(for item: PackStore.Installed?) -> [String] {
        guard let item else { return ["Choose a site pack"] }
        var reasons: [String] = []
        if !item.isUsable { reasons.append("The pack has validation errors") }
        if item.areas == nil { reasons.append("Prepare the base map") }
        let specs = item.imageSpecs
        if images.renderedCount(for: item) < specs.count { reasons.append("Render the junction images") }
        let missing = item.checks.missing(specs).count
        if missing > 0 { reasons.append("Check \(missing) junction\(missing == 1 ? "" : "s") in the preview") }
        return reasons
    }

    // MARK: Sessions

    func createSession(participant: String, sequence: StudySequence) {
        guard let item = packs.active, let pack = item.pack, blockers(for: item).isEmpty else { return }
        let record = SessionRecord(participant: participant, sequence: sequence, site: pack.config.id, packSHA256: pack.sha256,
                                   appBuild: DeviceInfo.appVersion, iosVersion: DeviceInfo.systemVersion, device: DeviceInfo.model,
                                   settings: (try? JSONAny.from(pack.settings)) ?? .null, created: Date())
        save(record)
    }

    func clearError() { lastError = nil }

    func closeSession() {
        guard runner == nil else { return }
        session = nil
    }

    func openSession(_ id: String) {
        guard runner == nil, let record = try? sessions.load(id) else { return }
        session = record
    }

    /// "Start leg": `leg_start`, the sync flash, then participant mode (spec §8 step 6).
    func startLeg(_ name: String) {
        guard runner == nil, var record = session, let leg = record.leg(name), !leg.isDone,
              let item = packs.installed.first(where: { $0.sha256 == record.packSHA256 }), let pack = item.pack,
              let routeLeg = pack.legs[leg.routeLeg], let url = sessions.logURL(session: record, leg: name) else {
            lastError = "That leg can't start: is its site pack still installed?"
            return
        }
        do {
            let clock = LegClock()
            let runner = try LegRunner(name: name, app: leg.app, routeLeg: routeLeg, settings: pack.settings, packSHA: pack.sha256,
                                       url: url, clock: clock)
            record.update(name) { $0.start = clock.startDate; $0.navPath = nil; $0.navPassed = nil }
            record.activeLeg = name
            save(record)
            attach(runner, settings: pack.settings, areas: item.areas)
            runner.start(.legStart(participant: record.participant, sequence: record.sequence.rawValue, app: leg.app.rawValue,
                                   route: leg.route, dir: leg.dir, sim: false))
        } catch {
            lastError = "The leg's log can't be opened: \(error.localizedDescription)"
        }
    }

    /// Ends the leg in progress, session or simulated.
    func endLeg(reason: String) {
        guard let runner else { return }
        runner.end(reason: reason)
        if !runner.isSimulated, var record = session {
            record.update(runner.name) {
                $0.end = Date()
                $0.endReason = reason
                $0.assisted = runner.assisted
                $0.fallbackCount = runner.wozCount
            }
            record.activeLeg = nil
            save(record)
        }
        self.runner = nil
        participant = nil
    }

    /// After a relaunch: the interrupted leg carries on in the same file (spec §8 Recovery).
    func resumeInterruptedLeg() {
        guard runner == nil, var record = sessions.interrupted(), let name = record.activeLeg, let leg = record.leg(name),
              let start = leg.start, let item = packs.installed.first(where: { $0.sha256 == record.packSHA256 }),
              let pack = item.pack, let routeLeg = pack.legs[leg.routeLeg], let url = sessions.logURL(session: record, leg: name) else { return }
        do {
            let restore = leg.navPath.map { (path: $0, passed: leg.navPassed ?? []) }
            let runner = try LegRunner(name: name, app: leg.app, routeLeg: routeLeg, settings: pack.settings, packSHA: pack.sha256,
                                       url: url, clock: LegClock(resuming: start), restore: restore)
            record.update(name) { $0.restarts += 1 }
            save(record)
            attach(runner, settings: pack.settings, areas: item.areas)
            runner.resume()
        } catch {
            lastError = "The interrupted leg can't be resumed: \(error.localizedDescription)"
        }
    }

    // MARK: Simulation (spec §9.1)

    /// A simulated walk on the active pack, logged under TestRuns, never in a session (spec S5).
    func startSimulation(routeLeg key: String, plan: SimulationPlan, speed: Double) {
        guard runner == nil, let item = packs.active, let pack = item.pack, let routeLeg = pack.legs[key] else {
            lastError = "Choose an active site pack first"
            return
        }
        let clock = LegClock()
        guard let script = plan.script(for: routeLeg, settings: pack.settings, startDate: clock.startDate) else {
            lastError = "The simulation's line or decision points don't exist on \(key)"
            return
        }
        do {
            let runner = try LegRunner(name: "sim-\(key)", app: .wayfarer, routeLeg: routeLeg, settings: pack.settings,
                                       packSHA: pack.sha256, url: sessions.testRunURL(routeLeg: key, date: clock.startDate),
                                       clock: clock, simulation: (Replay.run(script), speed))
            attach(runner, settings: pack.settings, areas: item.areas)
            runner.start(.legStart(participant: "SIM", sequence: "-", app: "wayfarer", route: routeLeg.route,
                                   dir: routeLeg.direction.rawValue, sim: true))
        } catch {
            lastError = "The test run's log can't be opened: \(error.localizedDescription)"
        }
    }

    // MARK: Helpers

    private func attach(_ runner: LegRunner, settings: SiteSettings, areas: AreaSet?) {
        participant = runner.app == .wayfarer ? ParticipantModel(runner: runner, settings: settings, areas: areas) : nil
        if !runner.isSimulated {
            runner.onProgress = { [weak self] path, passed in
                guard let self, var record = self.session else { return }
                record.update(runner.name) { $0.navPath = path; $0.navPassed = passed }
                self.save(record)
            }
        }
        self.runner = runner
    }

    private func save(_ record: SessionRecord) {
        session = record
        do { try sessions.save(record) } catch { lastError = "Session not saved: \(error.localizedDescription)" }
    }
}
