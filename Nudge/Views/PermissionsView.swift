import SwiftUI
import CoreLocation
import FamilyControls
import UserNotifications
import NudgeCore

extension AppState {
    var needsLocation: Bool {
        !config.zones.isEmpty && !locationManager.isAlwaysAuthorized
    }
    var needsNotifications: Bool {
        (notificationStatus == .notDetermined || notificationStatus == .denied) &&
            (config.rules.contains { $0.isEnabled && $0.warningBeforeMinutes > 0 && $0.periods.contains { $0.limit > 0 } }
             || (config.sharedBudget.isEnabled && config.sharedBudget.warningBeforeMinutes > 0))
    }
}

struct PermissionsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    permission("Bildschirmzeit", "hourglass", "Damit Nudge ausgewählte Apps und Websites sperren kann.",
                               granted: app.familyControlsStatus == .approved,
                               denied: app.familyControlsStatus == .denied) {
                        Task { await app.requestFamilyControlsAuthorization() }
                    }
                    Text("Optional").sectionTitle().padding(.top, 8)
                    permission("Mitteilungen", "bell.fill", "Für Warnungen kurz vor deinem Limit.",
                               granted: [.authorized, .ephemeral, .provisional].contains(app.notificationStatus),
                               denied: app.notificationStatus == .denied) {
                        Task { await app.requestNotificationPermission() }
                    }
                    permission("Standort", "location.fill", "Wähle „Immer“, wenn Nudge deine Orte auch im Hintergrund erkennen soll.",
                               granted: app.locationManager.isAlwaysAuthorized,
                               denied: app.locationManager.authorizationStatus != .notDetermined) {
                        app.locationManager.requestWhenInUseThenAlways()
                    }
                }.padding(18)
            }.background(Color.canvas)
            .navigationTitle("Freigaben")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
        }
    }

    private func permission(_ title: String, _ symbol: String, _ detail: String,
                            granted: Bool, denied: Bool, request: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SymbolTile(name: symbol)
                Text(title).font(.headline)
                Spacer()
                if granted { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).accessibilityLabel("Erlaubt") }
            }
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
            if !granted {
                Button(denied ? "Einstellungen öffnen" : "Erlauben") {
                    if denied {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } else { request() }
                }.buttonStyle(.bordered)
            }
        }.paperCard()
    }
}
