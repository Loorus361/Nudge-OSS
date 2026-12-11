import SwiftUI
import UIKit
@preconcurrency import UserNotifications
import NudgeCore

/// Uses the classic completion-handler UNUserNotificationCenterDelegate callbacks
/// so UIKit's completion handler is ALWAYS invoked on the Main Thread (fixing the
/// Swift 6 async-delegate background-thread crash on cold notification launches).
final class NudgeAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let rawTarget = response.notification.request.content.userInfo["unlockTarget"] as? String
        Task { @MainActor in
            AppState.shared.handleNotificationTarget(rawTarget)
        }
        completionHandler()
    }
}

@main
struct NudgeApp: App {
    @UIApplicationDelegateAdaptor(NudgeAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .onOpenURL { url in
                    appState.handleDeepLink(url)
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    appState.onAppBecomeActive()
                    while !Task.isCancelled {
                        let delay = 60 - Calendar.current.component(.second, from: Date())
                        do { try await Task.sleep(for: .seconds(delay)) } catch { break }
                        appState.refreshMinute()
                    }
                }
        }
    }
}
