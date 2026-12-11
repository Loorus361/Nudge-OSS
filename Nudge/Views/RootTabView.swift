import SwiftUI
import NudgeCore

struct RootTabView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var bindableState = appState

        TabView {
            TodayView()
                .tabItem {
                    Label("Heute", systemImage: "sun.max.fill")
                }

            RulesView()
                .tabItem {
                    Label("Regeln", systemImage: "hourglass")
                }

            HistoryView()
                .tabItem {
                    Label("Verlauf", systemImage: "chart.bar.fill")
                }

            ChallengesAndZonesView()
                .tabItem {
                    Label("Einrichtung", systemImage: "slider.horizontal.3")
                }
        }
        .sheet(item: $bindableState.activeChallenge, onDismiss: {
            appState.clearPendingTarget()
        }) { context in
            UnlockChallengeView(context: context)
        }
        .sheet(item: $bindableState.protectionSheet, onDismiss: appState.protectionSheetDismissed) { scope in
            SettingsLockSheet(scope: scope)
        }
        .overlay(alignment: .top) {
            if let message = appState.statusBannerMessage {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Color.lagoon, in: RoundedRectangle(cornerRadius: 18))
                    .shadow(radius: 6, y: 3)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture {
                        withAnimation { appState.statusBannerMessage = nil }
                    }
                    .task(id: message) {
                        try? await Task.sleep(for: .seconds(3.5))
                        await MainActor.run {
                            withAnimation {
                                if appState.statusBannerMessage == message {
                                    appState.statusBannerMessage = nil
                                }
                            }
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: appState.statusBannerMessage)
    }
}

#Preview("Erster Start") {
    let app = AppState()
    app.config = AppConfiguration()
    app.runtimeState = DailyRuntimeState()
    return RootTabView().environment(app)
}

#Preview("Mit Regeln") {
    let app = AppState()
    let daily = ScreenTimeRule(name: "Social Media", customDomains: ["example.org"])
    let focus = ScreenTimeRule(name: "Fokuszeit", customDomains: ["example.net"], dailyLimitMinutes: 0)
    app.config = AppConfiguration(rules: [daily, focus])
    app.familyControlsStatus = .approved
    app.notificationStatus = .authorized
    app.runtimeState = DailyRuntimeState()
    return RootTabView().environment(app)
}
