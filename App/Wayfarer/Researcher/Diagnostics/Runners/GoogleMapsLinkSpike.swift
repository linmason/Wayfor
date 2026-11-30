@preconcurrency import CoreLocation
import Observation
import StudyLog
import SwiftUI
import UIKit

/// Spike #8. Opens Google Maps walking navigation with the spec §7.1 link, 10 times, and records
/// whether it opened navigation or only a route preview. Mason also times Google Maps' turn
/// vibrations by hand and adds them as a note.
@Observable
final class GoogleMapsLinkSpike {
    enum Outcome: String, CaseIterable {
        case navigation
        case preview
        case other
        var label: String {
            switch self {
            case .navigation: "Navigation started"
            case .preview: "Route preview only"
            case .other: "Something else"
            }
        }
    }

    var awaitingAnswer = false
    private(set) var tries: [Outcome] = []
    private(set) var installed: Bool?
    private(set) var lastOpenOK: Bool?
    var distance_m = 400.0

    private let log: SpikeLog
    private let location: SpikeLocation
    static let holder = "8-gmaps-link"
    static let targetTries = 10

    init(log: SpikeLog, location: SpikeLocation) {
        self.log = log
        self.location = location
    }

    /// The spec §7.1 link: walking directions, straight into navigation.
    static func navigationURL(to destination: CLLocationCoordinate2D) -> URL {
        var components = URLComponents(string: "https://www.google.com/maps/dir/")!
        components.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: String(format: "%.6f,%.6f", destination.latitude, destination.longitude)),
            URLQueryItem(name: "travelmode", value: "walking"),
            URLQueryItem(name: "dir_action", value: "navigate"),
        ]
        return components.url!
    }

    func checkInstalled() {
        let ok = UIApplication.shared.canOpenURL(URL(string: "comgooglemaps://")!)
        installed = ok
        log.log(.googleMapsLink, "installed", [("ok", .bool(ok))])
    }

    func prepare() {
        location.start(for: Self.holder)
        checkInstalled()
    }

    func finish() {
        location.stop(for: Self.holder)
    }

    func open() {
        // A destination `distance_m` north of the phone, so Google Maps has a short walk to navigate.
        let here = location.lastFix?.coordinate ?? CLLocationCoordinate2D(latitude: 59.9116, longitude: 10.7335)
        let destination = CLLocationCoordinate2D(latitude: here.latitude + distance_m / 111_195, longitude: here.longitude)
        let url = Self.navigationURL(to: destination)
        let index = tries.count + 1
        UIApplication.shared.open(url) { [weak self] ok in
            guard let self else { return }
            self.lastOpenOK = ok
            self.awaitingAnswer = ok
            self.log.log(.googleMapsLink, "gmaps_open", [("try", .int(Int64(index))), ("url", .string(url.absoluteString)), ("ok", .bool(ok))])
        }
    }

    func answer(_ outcome: Outcome) {
        tries.append(outcome)
        awaitingAnswer = false
        log.log(.googleMapsLink, "outcome", [("try", .int(Int64(tries.count))), ("outcome", .string(outcome.rawValue))])
        if tries.count >= Self.targetTries { saveResult() }
    }

    func saveResult() {
        let navigation = tries.filter { $0 == .navigation }.count
        let summary = "\(navigation) of \(tries.count) opened navigation; installed: \(installed.map { $0 ? "yes" : "no" } ?? "–")"
        log.result(.googleMapsLink, summary: summary, [
            ("navigation", .int(Int64(navigation))), ("tries", .int(Int64(tries.count))),
            ("preview", .int(Int64(tries.filter { $0 == .preview }.count))),
        ])
    }
}

struct GoogleMapsLinkSpikeView: View {
    @Bindable var spike: GoogleMapsLinkSpike

    var body: some View {
        Form {
            SpikeHeader(check: .googleMapsLink)
            Section {
                LabeledContent("Google Maps installed", value: spike.installed.map { $0 ? "Yes" : "No" } ?? "–")
                Button("Open walking navigation (try \(spike.tries.count + 1) of \(GoogleMapsLinkSpike.targetTries))") {
                    spike.open()
                }
                .disabled(spike.awaitingAnswer)
                if spike.lastOpenOK == false {
                    Text("The link didn't open.").foregroundStyle(.red)
                }
            } footer: {
                Text("After each try, come back here and say what Google Maps showed. Time its turn vibrations by hand and add them with Diagnostics → Add a note.")
            }
            if spike.awaitingAnswer {
                Section("What did Google Maps show?") {
                    ForEach(GoogleMapsLinkSpike.Outcome.allCases, id: \.self) { outcome in
                        Button(outcome.label) { spike.answer(outcome) }
                    }
                }
            }
            if !spike.tries.isEmpty {
                Section("Tries") {
                    ForEach(Array(spike.tries.enumerated()), id: \.offset) { index, outcome in
                        SpikeStat(label: "\(index + 1)", value: outcome.label)
                    }
                    Button("Save the result now") { spike.saveResult() }
                }
            }
        }
        .onAppear { spike.prepare() }
        .onDisappear { spike.finish() }
    }
}
