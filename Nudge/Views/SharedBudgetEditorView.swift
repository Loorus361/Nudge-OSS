import SwiftUI
import NudgeCore

struct SharedBudgetEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State var budget: SharedBudgetConfig

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Gemeinsames Budget aktivieren", isOn: $budget.isEnabled)
                } footer: {
                    Text("Zählt die Nutzungszeit aller Regeln mit aktiviertem „Zählt ins gemeinsame Tagesbudget“ zusammen – damit du nicht trotz Einzellimits auf Stunden kommst.")
                }

                if budget.isEnabled {
                    Section("Limit & Ort") {
                        Picker("Gesamtlimit pro Tag", selection: $budget.dailyLimitMinutes) {
                            ForEach([15, 20, 30, 45, 60, 75, 90, 120], id: \.self) { min in
                                Text("\(min) Minuten insgesamt").tag(min)
                            }
                        }

                        Picker("Vorwarnung", selection: $budget.warningBeforeMinutes) {
                            Text("Aus").tag(0)
                            ForEach([3, 5, 10].filter { $0 < budget.dailyLimitMinutes }, id: \.self) { min in
                                Text("\(min) Min. vorher").tag(min)
                            }
                        }

                        Picker("Gilt für Ort", selection: $budget.zoneID) {
                            Text("Überall").tag(UUID?.none)
                            ForEach(appState.config.zones) { zone in
                                Label(zone.name, systemImage: zone.symbol).tag(Optional(zone.id))
                            }
                        }
                    }

                    Section("Freischaltung bei Erreichen") {
                        Toggle("Verlängerung über Hürde erlauben", isOn: $budget.unlockPolicy.allowUnlock)
                        if budget.unlockPolicy.allowUnlock {
                            Picker("Zeit pro Verlängerung", selection: $budget.unlockPolicy.extensionMinutes) {
                                ForEach([5, 10, 15, 20], id: \.self) { min in
                                    Text("+\(min) Minuten").tag(min)
                                }
                            }
                            Toggle("Fieser Zeichen-Code", isOn: $budget.unlockPolicy.allowCode)
                            Toggle("Emoji-Suche + Zeichen", isOn: $budget.unlockPolicy.allowEmojiCode)
                            Toggle("NFC-Tag scannen", isOn: $budget.unlockPolicy.allowNFC)
                            Toggle("QR-Code scannen", isOn: $budget.unlockPolicy.allowQR)
                        }
                    }
                }
            }
            .navigationTitle("Gemeinsames Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        appState.updateSharedBudget(budget)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
