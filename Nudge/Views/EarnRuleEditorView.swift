import SwiftUI
import FamilyControls
import NudgeCore

struct EarnRuleEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var earnRule: EarnRule
    @State private var selection: FamilyActivitySelection
    @State private var showPicker = false

    let isNew: Bool

    init(earnRule: EarnRule, isNew: Bool) {
        self._earnRule = State(initialValue: earnRule)
        self._selection = State(initialValue: earnRule.learningSelection)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lern-Aktivität") {
                    TextField("z. B. Koreanisch lernen", text: $earnRule.name)
                    Toggle("Aktiv", isOn: $earnRule.isEnabled)

                    Button {
                        showPicker = true
                    } label: {
                        HStack {
                            Label("Lern-App(s) wählen", systemImage: "book.fill")
                            Spacer()
                            Text(appCountLabel)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Picker("Lernzeit nötig", selection: $earnRule.requiredMinutes) {
                        ForEach([5, 10, 15, 20, 30], id: \.self) { min in
                            Text("\(min) Minuten nutzen").tag(min)
                        }
                    }

                    Picker("Belohnung", selection: $earnRule.rewardMinutes) {
                        ForEach([5, 10, 15, 20, 30, 45], id: \.self) { min in
                            Text("+\(min) Min. freischalten").tag(min)
                        }
                    }
                } header: {
                    Text("Tauschverhältnis")
                } footer: {
                    Text("Sobald du deine Lern-App so lange genutzt hast, werden die gewählten Regeln automatisch wieder freigegeben – ganz ohne Code-Hürde.")
                }

                Section {
                    Button {
                        earnRule.targetRuleIDs = []
                    } label: {
                        HStack {
                            Text("Alle aktuell pausierten Regeln")
                                .foregroundStyle(.primary)
                            Spacer()
                            if earnRule.targetRuleIDs.isEmpty {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }

                    ForEach(appState.config.rules) { rule in
                        let isSelected = earnRule.targetRuleIDs.contains(rule.id)
                        Button {
                            if isSelected {
                                earnRule.targetRuleIDs.removeAll { $0 == rule.id }
                            } else {
                                earnRule.targetRuleIDs.append(rule.id)
                            }
                        } label: {
                            HStack {
                                Text(rule.name).foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Was wird freigeschaltet?")
                }

                if !isNew {
                    Section {
                        Button("Lern-Freischaltung löschen", role: .destructive) {
                            appState.deleteEarnRule(earnRule)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Zeit verdienen" : "Lern-Regel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        var updated = earnRule
                        if updated.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            updated.name = "Lernen"
                        }
                        updated.learningSelection = selection
                        appState.upsertEarnRule(updated)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        }
    }

    private var appCountLabel: String {
        let count = selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
        return count == 0 ? "Noch nichts gewählt" : "\(count) gewählt"
    }
}
