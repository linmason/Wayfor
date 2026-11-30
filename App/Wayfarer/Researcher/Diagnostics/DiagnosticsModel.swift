import Foundation
import Observation

/// Holds the spike log, the shared location manager and one runner per check. The runners live
/// here, not in their views, so a check keeps running when you navigate away from it.
@Observable
final class DiagnosticsModel {
    let log: SpikeLog
    let location: SpikeLocation
    let vibration: VibrationSpike
    let liveActivity: LiveActivitySpike
    let backgroundLogging: BackgroundLoggingSpike
    let lockUnlock: LockSpike
    let flyover: FlyoverSpike
    let heading: HeadingSpike
    let compassView: CompassViewSpike
    let googleMapsLink: GoogleMapsLinkSpike
    let mapboxOffline: MapboxOfflineSpike

    init() {
        let log = SpikeLog()
        let location = SpikeLocation()
        self.log = log
        self.location = location
        vibration = VibrationSpike(log: log, location: location)
        liveActivity = LiveActivitySpike(log: log, location: location)
        backgroundLogging = BackgroundLoggingSpike(log: log, location: location)
        lockUnlock = LockSpike(log: log, location: location)
        flyover = FlyoverSpike(log: log)
        heading = HeadingSpike(log: log, location: location)
        compassView = CompassViewSpike(log: log, location: location)
        googleMapsLink = GoogleMapsLinkSpike(log: log, location: location)
        mapboxOffline = MapboxOfflineSpike(log: log)
    }
}
