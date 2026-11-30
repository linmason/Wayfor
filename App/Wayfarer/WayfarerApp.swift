import SwiftUI
import UserNotifications

@main
struct WayfarerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.diagnostics)
                .environment(model.study)
                // A site pack zip sent with AirDrop, or opened from Files (spec §8 step 1).
                .onOpenURL { url in
                    _ = try? model.study.packs.install(from: url)
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Show cue notifications even with the app in front, so the fallback cue can be checked unlocked too.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.sound, .list]
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(StudyModel.self) private var study

    var body: some View {
        if let runner = study.runner {
            // Participant mode while a leg runs; the leg panel is the only way out.
            LegScreen(runner: runner)
        } else {
            switch model.screen {
            case .start:
                StartScreen()
            case .researcher:
                ResearcherHome()
            }
        }
    }
}
