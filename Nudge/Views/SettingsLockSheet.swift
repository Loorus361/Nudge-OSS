import SwiftUI
import NudgeCore

struct SettingsLockSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedHours = 24
    private let durations: [(Int, String)] = [
        (12, "12 Stunden"),
        (24, "1 Tag (24 Std.)"),
        (72, "3 Tage"),
        (168, "7 Tage")
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if appState.isSettingsLocked {
                    lockedContent
                } else {
                    unlockedContent
                }
                Spacer()
            }
            .padding(20)
            .navigationTitle("Einstellungs-Sperre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var lockedContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 46))
                .foregroundStyle(.green)

            Text("Deine Regeln sind geschützt")
                .font(.title3.weight(.bold))

            Text("Noch \(appState.config.settingsLock.remainingDescription()) gesperrt. Solange die Sperre läuft, kannst du Limits und Regeln nicht heimlich lockern.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Divider().padding(.vertical, 4)

            Button(role: .destructive) {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    appState.startEmergencySettingsUnlock()
                }
            } label: {
                Label(
                    "Notfall-Entsperrung (\(appState.config.settingsLock.emergencyCodeLength) fiese Zeichen)",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
        }
    }

    private var unlockedContent: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.open.fill")
                .font(.system(size: 44))
                .foregroundStyle(.orange)

            Text("Einstellungen einloggen")
                .font(.title3.weight(.bold))

            Text("Sperrt alle Regeln, Budgets, Orte und Hürden für die gewählte Zeit. Danach kommst du vorzeitig nur noch über einen richtig langen Notfall-Code ran.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Picker("Dauer", selection: $selectedHours) {
                ForEach(durations, id: \.0) { hours, label in
                    Text(label).tag(hours)
                }
            }
            .pickerStyle(.segmented)

            Button {
                appState.lockSettings(forHours: selectedHours)
                appState.statusBannerMessage = "Einstellungen für \(durations.first(where: { $0.0 == selectedHours })?.1 ?? "\(selectedHours) Std.") gesperrt!"
                dismiss()
            } label: {
                Label("Jetzt einloggen & sperren", systemImage: "lock.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
