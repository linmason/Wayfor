import AudioToolbox
import Observation
import StudyLog
import SwiftUI
import UIKit
import UserNotifications

/// Spike #1. Fires a turn vibration again and again from the background with location running,
/// by one of two paths, while Mason counts how many he feels with the phone locked:
///
/// - `haptic`: `AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)`.
/// - `notification`: a plain local notification (active interruption level, since Time Sensitive
///   needs a paid team) with a silent sound, removed right after delivery.
@Observable
final class VibrationSpike {
    enum Path: String, CaseIterable, Identifiable {
        case haptic
        case notification
        var id: String { rawValue }
        var label: String { self == .haptic ? "System vibration" : "Local notification" }
    }

    var path: Path = .haptic
    var tries = 20
    var interval_s = 10
    var startDelay_s = 10
    var felt = 0
    private(set) var isRunning = false
    private(set) var fired = 0
    private(set) var finishedRun = false
    private(set) var notificationStatus = "Not checked"

    private let log: SpikeLog
    private let location: SpikeLocation
    @ObservationIgnored private var task: Task<Void, Never>?

    static let holder = "1-vibration"
    /// A 0.3 s silent WAV in the app bundle: the notification's sound, so it vibrates but stays quiet.
    static let silentSound = UNNotificationSoundName("silence.wav")

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        finishedRun = false
        fired = 0
        felt = 0
        location.start(for: Self.holder)
        let path = path, tries = tries, interval = interval_s, delay = startDelay_s
        log.log(.vibration, "start", [("path", .string(path.rawValue)), ("tries", .int(Int64(tries))),
                                      ("interval_s", .int(Int64(interval))), ("delay_s", .int(Int64(delay)))])
        task = Task { [weak self] in
            guard let self else { return }
            if path == .notification { await self.requestNotificationPermission() }
            try? await Task.sleep(for: .seconds(delay))
            for i in 1...tries {
                guard !Task.isCancelled else { break }
                await self.fire(path, index: i)
                try? await Task.sleep(for: .seconds(interval))
            }
            self.finish()
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        finish()
    }

    /// Saves how many vibrations Mason felt.
    func saveResult() {
        let rate = fired == 0 ? 0 : Double(felt) / Double(fired)
        let summary = String(format: "%@: felt %ld of %ld (%.0f%%)", path.label, felt, fired, rate * 100)
        log.result(.vibration, summary: summary, [("path", .string(path.rawValue)), ("felt", .int(Int64(felt))), ("fired", .int(Int64(fired)))])
        finishedRun = false
    }

    private func finish() {
        guard isRunning else { return }
        location.stop(for: Self.holder)
        isRunning = false
        finishedRun = true
        log.log(.vibration, "done", [("fired", .int(Int64(fired)))])
    }

    private func fire(_ path: Path, index: Int) async {
        let app = UIApplication.shared.applicationState.logName
        let protected = UIApplication.shared.isProtectedDataAvailable
        switch path {
        case .haptic:
            AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            log.log(.vibration, "try", [("i", .int(Int64(index))), ("path", "haptic"), ("app", .string(app)), ("unlocked", .bool(protected))])
        case .notification:
            let id = "spike-cue-\(index)"
            let content = UNMutableNotificationContent()
            content.title = "Wayfarer"
            content.body = "Turn"
            content.sound = UNNotificationSound(named: Self.silentSound)
            content.interruptionLevel = .active
            let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
            var errorText: String?
            do {
                try await UNUserNotificationCenter.current().add(request)
            } catch {
                errorText = String(describing: error)
            }
            log.log(.vibration, "try", [("i", .int(Int64(index))), ("path", "notification"), ("app", .string(app)),
                                        ("unlocked", .bool(protected)), ("error", errorText.map(JSONValue.string) ?? .null)])
            // Removed after delivery so it leaves nothing on the lock screen.
            Task {
                try? await Task.sleep(for: .seconds(2))
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
            }
        }
        fired += 1
    }

    private func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        let settings = await center.notificationSettings()
        notificationStatus = granted ? "Allowed (sound \(settings.soundSetting == .enabled ? "on" : "off"))" : "Not allowed"
        log.log(.vibration, "notification_permission", [("granted", .bool(granted)), ("sound", .bool(settings.soundSetting == .enabled))])
    }
}

struct VibrationSpikeView: View {
    @Bindable var spike: VibrationSpike

    var body: some View {
        Form {
            SpikeHeader(check: .vibration)
            Section {
                Picker("Path", selection: $spike.path) {
                    ForEach(VibrationSpike.Path.allCases) { Text($0.label).tag($0) }
                }
                Stepper("Tries: \(spike.tries)", value: $spike.tries, in: 1...40)
                Stepper("Every \(spike.interval_s) s", value: $spike.interval_s, in: 3...60)
                Stepper("Start after \(spike.startDelay_s) s", value: $spike.startDelay_s, in: 0...60)
            }
            .disabled(spike.isRunning)
            Section {
                if spike.isRunning {
                    Text("Lock the phone now. Fired \(spike.fired) of \(spike.tries).").monospacedDigit()
                    Button("Stop", role: .destructive) { spike.cancel() }
                } else {
                    Button("Start") { spike.start() }
                }
                if spike.path == .notification {
                    LabeledContent("Notifications", value: spike.notificationStatus)
                }
            } footer: {
                Text("Run each path once. Keep Focus modes off. Count the vibrations you feel while the phone is locked.")
            }
            if spike.finishedRun {
                Section("How many did you feel?") {
                    Stepper("Felt \(spike.felt) of \(spike.fired)", value: $spike.felt, in: 0...max(spike.fired, 1))
                    Button("Save the result") { spike.saveResult() }
                }
            }
        }
    }
}
