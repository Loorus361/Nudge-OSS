import SwiftUI
import UserNotifications
import NudgeCore

final class NudgeNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NudgeNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let rawTarget = response.notification.request.content.userInfo["unlockTarget"] as? String
        await MainActor.run {
            AppState.shared.handleNotificationTarget(rawTarget)
        }
    }
}

@main
struct NudgeApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState.shared

    init() {
        UNUserNotificationCenter.current().delegate = NudgeNotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .onOpenURL { url in
                    appState.handleDeepLink(url)
                }
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active {
                        appState.onAppBecomeActive()
                    }
                }
                .task {
                    appState.onAppBecomeActive()
                }
        }
    }
}
