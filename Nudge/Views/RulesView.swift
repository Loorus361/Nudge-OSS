import SwiftUI
import NudgeCore

struct RulesView: View {
    @Environment(AppState.self) private var appState
    @State private var editingRule: ScreenTimeRule?
    @State private var isCreatingNewRule = false
    @State private var showSharedBudgetEditor = false
    @State private var editingEarnRule: EarnRule?
    @State private var isCreatingEarnRule = false

    var body: some View {
        NavigationStack {
            List {
                if appState.isSettingsLocked {
                    Section {
                        Button {
                            appState.showSettingsLockSheet = true
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Einstellungen sind gesperrt")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Noch \(appState.config.settingsLock.remainingDescription()) · Änderungen blockiert")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                // MARK: Individual Rules
                Section {
                    if appState.config.rules.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Starte einfach mit einer Vorlage oder einer eigenen Regel:")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Button {
                                createStarterRule(
                                    name: "Zuhause – YouTube & X",
                                    limit: 30,
                                    allowUnlock: true
                                )
                            } label: {
                                Label("Vorlage: Zuhause (30 Min. + Hürden)", systemImage: "house.fill")
                            }
                            .disabled(appState.isSettingsLocked)

                            Button {
                                createStarterRule(
                                    name: "Arbeit – Fokus",
                                    limit: 0,
                                    allowUnlock: false
                                )
                            } label: {
                                Label("Vorlage: Arbeit (Sofort gesperrt)", systemImage: "briefcase.fill")
                            }
                            .disabled(appState.isSettingsLocked)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(appState.config.rules) { rule in
                            Button {
                                if appState.isSettingsLocked {
                                    appState.showSettingsLockSheet = true
                                } else {
                                    editingRule = rule
                                }
                            } label: {
                                ruleRow(rule)
                            }
                            .foregroundStyle(.primary)
                        }
                        .onDelete { offsets in
                            guard !appState.isSettingsLocked else {
                                appState.showSettingsLockSheet = true
                                return
                            }
                            for index in offsets {
                                appState.deleteRule(appState.config.rules[index])
                            }
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            isCreatingNewRule = true
                        }
                    } label: {
                        Label("Neue Regel anlegen", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("App- & Website-Regeln")
                } footer: {
                    Text("Jede Regel kombiniert Apps/Webseiten mit optionalem Ort, Uhrzeit, Tageslimit und Freischalt-Hürde.")
                }

                // MARK: Shared Daily Budget
                Section {
                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            showSharedBudgetEditor = true
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Gemeinsames Gesamtbudget")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(appState.config.sharedBudget.isEnabled
                                     ? "Max. \(appState.config.sharedBudget.dailyLimitMinutes) Min./Tag über alle verknüpften Regeln"
                                     : "Aus – verhindert, dass sich Einzellimits zu Stunden summieren")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(appState.config.sharedBudget.isEnabled ? "An" : "Aus")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(appState.config.sharedBudget.isEnabled ? .green : .secondary)
                        }
                    }
                } header: {
                    Text("Gemeinsames Tagesbudget")
                }

                // MARK: Earn Rules (Korean Learning etc.)
                Section {
                    ForEach(appState.config.earnRules) { earn in
                        Button {
                            if appState.isSettingsLocked {
                                appState.showSettingsLockSheet = true
                            } else {
                                editingEarnRule = earn
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(earn.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("\(earn.requiredMinutes) Min. nutzen → +\(earn.rewardMinutes) Min. Freischaltung")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: earn.isEnabled ? "sparkles" : "pause.circle")
                                    .foregroundStyle(earn.isEnabled ? .teal : .secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        guard !appState.isSettingsLocked else {
                            appState.showSettingsLockSheet = true
                            return
                        }
                        for index in offsets {
                            appState.deleteEarnRule(appState.config.earnRules[index])
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            isCreatingEarnRule = true
                        }
                    } label: {
                        Label("Lern-Freischaltung hinzufügen (z. B. Koreanisch)", systemImage: "sparkles")
                    }
                } header: {
                    Text("Zeit verdienen durch gute Apps")
                } footer: {
                    Text("Beispiel: 10 Minuten in deiner Koreanisch-App schalten automatisch +15 Minuten YouTube wieder frei.")
                }
            }
            .navigationTitle("Regeln")
            .sheet(item: $editingRule) { rule in
                RuleEditorView(rule: rule, isNew: false)
            }
            .sheet(isPresented: $isCreatingNewRule) {
                RuleEditorView(rule: ScreenTimeRule(name: ""), isNew: true)
            }
            .sheet(isPresented: $showSharedBudgetEditor) {
                SharedBudgetEditorView(budget: appState.config.sharedBudget)
            }
            .sheet(item: $editingEarnRule) { earn in
                EarnRuleEditorView(earnRule: earn, isNew: false)
            }
            .sheet(isPresented: $isCreatingEarnRule) {
                EarnRuleEditorView(earnRule: EarnRule(), isNew: true)
            }
        }
    }

    private func createStarterRule(name: String, limit: Int, allowUnlock: Bool) {
        let starter = ScreenTimeRule(
            name: name,
            dailyLimitMinutes: limit,
            warningBeforeMinutes: limit > 5 ? 5 : 0,
            unlockPolicy: RuleUnlockPolicy(allowUnlock: allowUnlock, extensionMinutes: 10)
        )
        editingRule = starter
    }

    private func ruleRow(_ rule: ScreenTimeRule) -> some View {
        let zoneName = appState.config.zones.first(where: { $0.id == rule.zoneID })?.name

        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(rule.name.isEmpty ? "Unbenannte Regel" : rule.name)
                        .font(.headline)
                    if !rule.isEnabled {
                        Text("Aus")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.secondary.opacity(0.15), in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }

                Text(rule.targetSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Text(zoneName ?? "Überall")
                    if rule.timeWindow.enabled {
                        Text("· \(rule.timeWindow.formattedRange)")
                    }
                    Text("· \(rule.dailyLimitMinutes == 0 ? "Sofort sperren" : "\(rule.dailyLimitMinutes) Min.")")
                    if !rule.unlockPolicy.allowUnlock {
                        Text("· Strikt")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
    }
}
