import Foundation
import SitePack

/// The Oslo development pack, bundled with the app (SitePacks/oslo-dev). Phase 2 only loads and
/// validates it; importing, installing and `-WFInstallPack` come in Phase 3.
nonisolated enum BundledDevPack {
    static let name = "oslo-dev"

    static var url: URL? { Bundle.main.url(forResource: name, withExtension: nil) }

    /// One line for the researcher screen: whether it loads, and its hash prefix.
    static let status: String = {
        guard let url else { return "Not bundled" }
        do {
            let (pack, report) = try SitePackLoader.load(folder: url)
            guard let pack else { return "Blocked: \(report.errors.count) errors" }
            let warnings = report.warnings.isEmpty ? "" : ", \(report.warnings.count) warnings"
            return "\(pack.config.id): \(pack.legs.count) legs\(warnings), \(pack.sha256.prefix(8))"
        } catch {
            return "Unreadable: \(error.localizedDescription)"
        }
    }()
}
