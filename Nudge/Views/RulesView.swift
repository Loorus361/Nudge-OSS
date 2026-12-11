import SwiftUI
import NudgeCore

struct RulesView: View {
    @Environment(AppState.self) private var app
    @State private var draft: ScreenTimeRule?
    @State private var editBudget = false
    @State private var templates = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if app.isSettingsLocked {
                        Button { app.protectionSheet = .all } label: {
                            ActionRow(icon: "lock.fill", title: "Änderungen gesperrt",
                                      detail: "Noch \(app.config.settingsLock.remainingDescription())").paperCard()
                        }.buttonStyle(.plain)
                    }
                    Button { open(ScreenTimeRule(name: "")) } label: {
                        Label("Neue Regel", systemImage: "plus").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                    }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 17))
                    if !app.config.rules.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Apps & Websites").sectionTitle()
                            ForEach(app.config.rules) { rule in
                                ruleCard(rule)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if app.config.rules.isEmpty {
                            Text("Vorlagen").sectionTitle()
                        } else {
                            Button { withAnimation { templates.toggle() } } label: {
                                HStack {
                                    Text("Vorlagen").sectionTitle()
                                    Spacer()
                                    Image(systemName: templates ? "chevron.up" : "chevron.down").font(.subheadline.bold())
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if templates || app.config.rules.isEmpty { TemplateList(select: open) }
                    }
                    if app.config.rules.contains(where: { $0.unlockPolicy.allowLearningApp }) {
                        learningSettings
                    }
                    BudgetCard { editBudget = true }
                }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
            }
            .background(Color.canvas)
            .navigationTitle("Regeln")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { ProtectionButton() } }
            .sheet(item: $draft) { rule in
                RuleEditorView(rule: rule, isNew: !app.config.rules.contains { $0.id == rule.id })
            }
            .sheet(isPresented: $editBudget) { SharedBudgetEditorView(budget: app.config.sharedBudget) }
        }
    }

    private var learningSettings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Lernbonus", systemImage: "book.fill").font(.headline)
                Spacer()
                Picker("Tagesziel", selection: Binding(get: { app.config.learningGoal }, set: { minutes in
                    var updated = app.config
                    updated.learningResetMinutes = minutes
                    app.saveConfiguration(updated)
                })) {
                    Text("Aus").tag(0)
                    ForEach([5, 10, 15, 20, 25, 30, 45, 60, 90, 120], id: \.self) { Text("\($0) Min.").tag($0) }
                }.labelsHidden().disabled(app.isSettingsLocked)
            }
            Text("Alle Lern-Apps zählen zusammen. Einmal pro Tag bekommst du für eine gesperrte Regel das volle Limit zurück. Bei Sofortsperren gilt die eingestellte Bonuszeit.")
                .font(.footnote).foregroundStyle(.secondary)
        }.paperCard()
    }

    private func ruleCard(_ rule: ScreenTimeRule) -> some View {
        let until = app.deadline(for: .rule(rule.id))
        return VStack(alignment: .leading, spacing: 13) {
            Button { open(rule) } label: {
                ActionRow(icon: rule.symbol, title: rule.name, detail: rule.targetSummary,
                          tint: rule.isEnabled ? .accentColor : .secondary)
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 5) {
                if let plan = rule.weeklyPlan {
                    ForEach(plan) { period in
                        Text(period.dayLabel + " · " + period.summary).font(.footnote.weight(.medium))
                    }
                } else {
                    Text(rule.limitLabel + (rule.unlockPolicy.allowUnlock ? "" : " · Strikt")).font(.subheadline.bold())
                }
                Text(rule.schedule(in: app.config)).font(.footnote).foregroundStyle(.secondary)
            }
            Divider()
            HStack(spacing: 14) {
                Button {
                    app.protectionSheet = app.protection(for: rule.id) ?? .rule(rule.id)
                } label: {
                    Label(until.map(SettingsLockSheet.deadlineText) ?? (app.isSettingsLocked ? "Geschützt" : "Schützen"),
                          systemImage: app.protection(for: rule.id) == nil ? "lock.open" : "lock.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 40)
                }
                .accessibilityLabel(until == nil ? "\(rule.name) schützen" : "Schutz für \(rule.name) anzeigen")
                Spacer(minLength: 0)
                Button {
                    var copy = rule
                    copy.id = UUID()
                    copy.name += " · Kopie"
                    open(copy)
                } label: {
                    Image(systemName: "doc.on.doc").frame(width: 40, height: 40)
                }
                .accessibilityLabel("\(rule.name) duplizieren")
                .disabled(app.isSettingsLocked)
                Toggle("Regel aktiv", isOn: Binding(get: { rule.isEnabled }, set: { value in
                    var updated = rule
                    updated.isEnabled = value
                    app.upsertRule(updated)
                })).labelsHidden().accessibilityLabel("\(rule.name) aktiv")
                .disabled(app.protection(for: rule.id) != nil)
            }
        }.paperCard()
    }

    private func open(_ rule: ScreenTimeRule) {
        if let protection = app.protection(for: rule.id) { app.protectionSheet = protection } else { draft = rule }
    }
}
