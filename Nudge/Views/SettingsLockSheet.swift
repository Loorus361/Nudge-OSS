import SwiftUI
import NudgeCore

struct SettingsLockSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let scope: ProtectionScope

    @State private var confirmLock = false
    @State private var hours = 24

    private var rule: ScreenTimeRule? {
        guard case .rule(let id) = scope else { return nil }
        return app.config.rules.first { $0.id == id }
    }

    private var heading: String {
        if let rule { return rule.name }
        return "Alle Einstellungen"
    }

    private var explanation: String {
        guard let rule else {
            return "Die Komplettsperre schützt alle Einstellungen. Einzelne Regeln bleiben danach so lange geschützt, wie du es für sie festgelegt hast."
        }
        var details = ["Limit", "Zeiten", "Hürden"]
        if rule.zoneID != nil { details.append("Ort") }
        if rule.unlockPolicy.allowUnlock && rule.unlockPolicy.allowQR { details.append("QR-Code") }
        if rule.unlockPolicy.allowUnlock && rule.unlockPolicy.allowNFC && !app.config.nfcTags.isEmpty { details.append("verknüpfte NFC-Tags") }
        let items = details.formatted(.list(type: .and).locale(Locale(identifier: "de_DE")))
        return "\(items) bleiben fest. Du kannst diese Regel weder ändern noch löschen. Andere Regeln bleiben bearbeitbar."
    }

    private var chosenDeadline: Date {
        hours == 0 ? .distantFuture : Date.now.addingTimeInterval(Double(hours) * 3600)
    }

    static func deadlineText(_ date: Date) -> String {
        guard date != .distantFuture else { return "Unbefristet" }
        return "Bis \(date.formatted(.dateTime.locale(Locale(identifier: "de_DE")).day().month(.abbreviated).hour().minute())) Uhr"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    let until = app.deadline(for: scope)
                    Image(systemName: until == nil ? "lock.open.fill" : "lock.shield.fill")
                        .font(.system(size: 36)).foregroundStyle(Color.accentColor)
                    Text(heading).font(.title2.bold()).fontDesign(.rounded)
                    if let rule {
                        Text("\(rule.isEnabled ? rule.limitLabel : "Regel ist aus") · \(rule.schedule(in: app.config))")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.accentColor)
                    }
                    if let periods = rule?.weeklyPlan {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(periods) { period in
                                Text(period.dayLabel + " · " + period.summary).font(.footnote.weight(.medium))
                            }
                        }.paperCard(12)
                    }
                    Text(explanation)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let until {
                        Label(Self.deadlineText(until), systemImage: "lock.fill").font(.headline)
                        Button(role: .destructive) {
                            app.requestEmergencyUnlock(scope)
                        } label: {
                            Text("Mit Notfallcode entsperren").frame(maxWidth: .infinity).padding(.vertical, 6)
                        }.buttonStyle(.bordered)
                        Text("Dafür musst du \(app.config.settingsLock.emergencyCodeLength) Zeichen abtippen.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        durationControls
                    }
                }
                .multilineTextAlignment(.center)
                .padding(22)
            }
            .background(Color.canvas)
            .navigationTitle(scope == .all ? "Komplettsperre" : "Regelschutz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Schließen") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.65), .large])
    }

    private var durationControls: some View {
        VStack(spacing: 14) {
            Picker("Dauer", selection: $hours) {
                Text("12 Stunden").tag(12)
                Text("1 Tag").tag(24)
                Text("3 Tage").tag(72)
                Text("7 Tage").tag(168)
                if scope != .all { Text("Unbefristet").tag(0) }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity).paperCard(6)
            Text(hours == 0 ? "Nur per Notfallcode aufhebbar" : Self.deadlineText(chosenDeadline))
                .font(.subheadline.bold()).monospacedDigit()
            Button { confirmLock = true } label: {
                Label(scope == .all ? "Alle Einstellungen schützen" : "Diese Regel schützen", systemImage: "lock.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .confirmationDialog("„\(heading)“ schützen?", isPresented: $confirmLock, titleVisibility: .visible) {
                Button(hours == 0 ? "Unbefristet schützen" : "Für \(hours) Stunden schützen") {
                    app.protect(scope, until: chosenDeadline)
                    dismiss()
                }
            } message: {
                Text("Zum Entsperren \(hours == 0 ? "" : "vor Ablauf ")musst du \(app.config.settingsLock.emergencyCodeLength) Zeichen abtippen.")
            }
        }
    }
}
