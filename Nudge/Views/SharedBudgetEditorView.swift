import SwiftUI
import NudgeCore

struct SharedBudgetEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State var budget: SharedBudgetConfig

    @State private var participants: Set<UUID>?

    private var selected: Set<UUID> {
        participants ?? Set(appState.config.rules.filter(\.includeInSharedBudget).map(\.id))
    }

    private var missingRule: Bool {
        !appState.config.rules.contains { selected.contains($0.id) && $0.isEnabled && $0.hasMeasuredTargets }
    }

    private var missingChallenge: Bool {
        budget.unlockPolicy.allowUnlock && !budget.unlockPolicy.hasAvailableChallenge(in: appState.config)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Gemeinsames Budget aktivieren", isOn: $budget.isEnabled)
                } footer: {
                    Text("Die ausgewählten Regeln teilen sich ein Limit. Einzelne Sperren gelten weiterhin.")
                }

                if budget.isEnabled {
                    Section {
                        ForEach(appState.config.rules) { rule in
                            Toggle(isOn: Binding(get: { selected.contains(rule.id) }, set: { include in
                                var ids = selected
                                if include { ids.insert(rule.id) } else { ids.remove(rule.id) }
                                participants = ids
                            })) {
                                VStack(alignment: .leading) {
                                    if appState.protection(for: rule.id) != nil {
                                        Label(rule.name, systemImage: "lock.fill")
                                    } else {
                                        Text(rule.name)
                                    }
                                    if !rule.isEnabled || !rule.hasMeasuredTargets {
                                        Text(!rule.isEnabled ? "Ausgeschaltet" : "Ohne messbare Nutzung")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .disabled(appState.protection(for: rule.id) != nil)
                        }
                    } header: {
                        Text("Verknüpfte Regeln")
                    } footer: {
                        if missingRule { Text("Wähle mindestens eine aktive Regel mit Apps aus der Bildschirmzeit-Auswahl.").foregroundStyle(Color.ember) }
                    }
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

                    Section("Freischalten") {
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
                            if missingChallenge {
                                Text("Wähle mindestens eine verfügbare Hürde.").foregroundStyle(Color.ember)
                            }
                        }
                    }
                }
            }
            .nudgeForm()
            .navigationTitle("Tagesbudget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        var config = appState.config
                        config.sharedBudget = budget
                        for index in config.rules.indices {
                            config.rules[index].includeInSharedBudget = selected.contains(config.rules[index].id)
                        }
                        appState.saveConfiguration(config)
                        dismiss()
                    }
                    .disabled(budget.isEnabled && (missingRule || missingChallenge))
                }
            }
        }
    }
}
