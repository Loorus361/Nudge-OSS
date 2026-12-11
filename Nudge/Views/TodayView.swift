import SwiftUI
import FamilyControls
import NudgeCore

struct TodayView: View {
    @Environment(AppState.self) private var app
    @State private var draft: ScreenTimeRule?
    @State private var editBudget = false
    @State private var permissions = false

    private var rules: [ScreenTimeRule] { app.config.rules }
    private var enabled: [ScreenTimeRule] { rules.filter(\.isEnabled) }
    private var ready: Bool { app.familyControlsStatus == .approved }
    private var scoped: [ScreenTimeRule] {
        enabled.filter { NudgeEngine.isRuleInScope($0, activeZoneIDs: app.runtimeState.activeZoneIDs) }
    }
    private var blocked: [ScreenTimeRule] {
        scoped.filter { NudgeEngine.isRuleCurrentlyShielded($0, config: app.config, state: app.runtimeState) }
    }
    private var headline: String {
        if rules.isEmpty { return "Deine Zeit,\ndeine Regeln." }
        if !ready { return "Freigabe fehlt" }
        if enabled.isEmpty { return "Alle Regeln aus" }
        if !blocked.isEmpty { return blocked.count == 1 ? "1 Sperre aktiv" : "\(blocked.count) Sperren aktiv" }
        if scoped.isEmpty { return "Gerade frei" }
        return scoped.count == 1 ? "1 Regel aktiv" : "\(scoped.count) Regeln aktiv"
    }
    private var caption: String {
        if rules.isEmpty { return "Wähle, welche Apps du bewusster nutzen willst." }
        if !ready { return "Erlaube Bildschirmzeit, damit deine Regeln greifen." }
        if enabled.isEmpty { return "Aktiviere eine Regel, um wieder zu starten." }
        if scoped.isEmpty { return "Zurzeit greift keine deiner Regeln." }
        let zones = app.config.zones.filter { app.runtimeState.activeZoneIDs.contains($0.id) }
        if !zones.isEmpty { return zones.map(\.name).joined(separator: ", ") }
        return blocked.isEmpty ? "Aktuell ist nichts gesperrt." : "Die gesperrten Apps findest du unten."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PebbleBanner {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(Date.now.formatted(.dateTime.locale(Locale(identifier: "de_DE")).weekday(.wide).day().month(.wide)))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color(red: 1, green: 0.77, blue: 0.54))
                            Text(headline).font(.system(.title, design: .rounded, weight: .bold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(caption).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if rules.isEmpty {
                        Button { open(ScreenTimeRule(name: "")) } label: {
                            Label("Eigene Regel erstellen", systemImage: "plus")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 9)
                        }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.roundedRectangle(radius: 17))
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Mit Vorlage starten").sectionTitle()
                            TemplateList(select: open)
                        }
                    } else {
                        if !ready || app.needsLocation || app.needsNotifications {
                            Button { permissions = true } label: {
                                ActionRow(icon: "exclamationmark.triangle.fill",
                                          title: !ready ? "Bildschirmzeit erlauben" : app.needsLocation ? "Standort prüfen" : "Vorwarnungen aktivieren",
                                          detail: !ready ? "Freigaben verwalten" : app.needsLocation ? "Für automatische Ortswechsel" : "Für Hinweise vor dem Limit",
                                          tint: .ember).paperCard()
                            }.buttonStyle(.plain)
                        }
                        if ready && app.config.rules.contains(where: \.tracksLearning) {
                            LearningDayCard()
                        }
                        if app.config.sharedBudget.isEnabled {
                            BudgetCard { editBudget = true }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Deine Regeln").sectionTitle()
                                Spacer()
                                Button { open(ScreenTimeRule(name: "")) } label: {
                                    Label("Neu", systemImage: "plus").font(.subheadline.bold())
                                }.buttonStyle(.bordered)
                            }
                            ForEach(rules.sorted { priority($0) < priority($1) }) { rule in
                                TodayRuleCard(rule: rule) { open(rule) }
                            }
                        }
                    }
                    if app.isSettingsLocked {
                        Button { app.protectionSheet = .all } label: {
                            ActionRow(icon: "lock.shield.fill", title: "Einstellungen geschützt",
                                      detail: "Noch \(app.config.settingsLock.remainingDescription())").paperCard()
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
            }
            .background(Color.canvas)
            .navigationTitle("Heute")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { permissions = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Freigaben")
                }
                ToolbarItem(placement: .topBarTrailing) { ProtectionButton() }
            }
            .refreshable {
                if app.locationManager.isAtLeastWhenInUse && !app.config.zones.isEmpty {
                    app.locationManager.requestOneTimeLocation()
                }
                app.onAppBecomeActive()
            }
            .sheet(item: $draft) { rule in
                RuleEditorView(rule: rule, isNew: !rules.contains { $0.id == rule.id })
            }
            .sheet(isPresented: $editBudget) { SharedBudgetEditorView(budget: app.config.sharedBudget) }
            .sheet(isPresented: $permissions) { PermissionsView() }
        }
    }

    private func priority(_ rule: ScreenTimeRule) -> Int {
        switch NudgeEngine.status(of: rule, config: app.config, state: app.runtimeState) {
        case .blocked: 0
        case .bonus: 1
        case .monitoring: 2
        case .scheduled, .away, .missingTargets: 3
        case .disabled: 4
        }
    }

    private func open(_ rule: ScreenTimeRule) {
        if let protection = app.protection(for: rule.id) { app.protectionSheet = protection } else { draft = rule }
    }
}

private struct TodayRuleCard: View {
    @Environment(AppState.self) private var app
    let rule: ScreenTimeRule
    let edit: () -> Void
    private var status: RuleStatus {
        NudgeEngine.status(of: rule, config: app.config, state: app.runtimeState)
    }
    private var ready: Bool { app.familyControlsStatus == .approved }
    private var label: String {
        if !ready && rule.isEnabled { return "Freigabe fehlt" }
        switch status {
        case .disabled: return "Aus"
        case .missingTargets: return "Auswahl fehlt"
        case .scheduled:
            if let date = rule.nextStart(after: Date()) {
                return "Frei bis " + date.formatted(.dateTime.locale(Locale(identifier: "de_DE")).weekday(.abbreviated).hour().minute())
            }
            return String(format: "Ab %02d:%02d Uhr", rule.timeWindow.startHour, rule.timeWindow.startMinute)
        case .away: return "Anderer Ort"
        case .monitoring: return "Aktiv"
        case .bonus: return "Bonus aktiv"
        case .blocked(.sharedBudget): return "Tagesbudget erreicht"
        case .blocked(.rule): return "Gesperrt"
        }
    }
    private var tint: Color {
        switch status {
        case .blocked, .missingTargets: .ember
        case .bonus, .monitoring: .accentColor
        default: .secondary
        }
    }

    var body: some View {
        let policy = rule.unlockPolicy
        let used = app.runtimeState.extensionsUsedByRule[rule.id] ?? 0
        let offer = rule.offer(in: app.runtimeState)
        VStack(alignment: .leading, spacing: 12) {
            Button(action: edit) {
                ActionRow(icon: rule.symbol, title: rule.name, detail: rule.schedule(in: app.config), tint: tint)
            }.buttonStyle(.plain)
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack { statusLabel; Spacer(); limit }
                VStack(alignment: .leading) { statusLabel; limit }
            }
            if ready && app.runtimeState.failedSchedules?.contains(rule.id) == true {
                Label("iOS konnte den Zeitplan nicht aktivieren. Reduziere die Zahl der Zeiträume und aktualisiere erneut.", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(Color.ember)
            } else if ready, let estimate = NudgeEngine.estimate(for: rule, config: app.config, state: app.runtimeState) {
                LiveTimeRow(rule: rule, estimate: estimate)
            }
            if let until = app.deadline(for: .rule(rule.id)) {
                Label("Regelschutz · " + SettingsLockSheet.deadlineText(until), systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if used > 0 {
                Text(policy.maxExtensionsPerDay.map { "\(used) von \($0) Verlängerungen genutzt" } ?? "\(used)× verlängert")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if ready, status == .blocked(.rule(rule.id)), rule.permitsUnlock() {
                if policy.allowLearningApp && policy.hasLearningApps {
                    LearningRewardButton(rule: rule)
                    LearningHurdleProgress(rule: rule)
                }
                if let until = offer.waitUntil {
                    Label("Nächste Hürde ab \(until.formatted(date: .omitted, time: .shortened)) Uhr", systemImage: "clock")
                        .font(.footnote).foregroundStyle(Color.ember)
                } else if NudgeEngine.canStartChallenge(for: .rule(rule.id), config: app.config, state: app.runtimeState) {
                    if policy.allowCode || policy.allowEmojiCode || policy.allowNFC || policy.allowQR {
                        if rule.adaptiveHurdles == true && offer.level > 0 {
                            Text("Schnelle Wiederholung · Stufe \(offer.level + 1)").font(.footnote).foregroundStyle(Color.ember)
                        }
                        UnlockButton(target: .rule(rule.id), minutes: offer.minutes)
                    }
                } else {
                    Text(policy.maxExtensionsPerDay.map { used >= $0 } == true ?
                         "Alle Hürden für heute genutzt." : "Wähle eine verfügbare Hürde.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }.paperCard()
    }
    private var statusLabel: some View {
        Text(label).font(.subheadline.bold()).foregroundStyle(tint)
    }
    private var limit: some View {
        Text(rule.weeklyPlan != nil && rule.period() == nil ? "Wochenplan" : rule.limitLabel).font(.subheadline).foregroundStyle(.secondary)
    }
}

private struct UnlockButton: View {
    @Environment(AppState.self) private var app
    let target: UnlockTarget
    let minutes: Int
    var body: some View {
        Button { app.startUnlockChallenge(for: target) } label: {
            Label("+\(minutes) Min. freischalten", systemImage: "key.fill")
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
        }.buttonStyle(.borderedProminent)
    }
}

struct BudgetCard: View {
    @Environment(AppState.self) private var app
    let edit: () -> Void
    var body: some View {
        let budget = app.config.sharedBudget
        let state = app.runtimeState
        let active = NudgeEngine.isSharedBudgetInScope(app.config, activeZoneIDs: state.activeZoneIDs)
        let status = !active ? "Zurzeit inaktiv" : state.isSharedBudgetTemporarilyUnlocked() ? "Bonus aktiv" :
            state.sharedBudgetLimitReached ? "Aufgebraucht" : "Gemeinsam für alle verknüpften Regeln"
        VStack(spacing: 14) {
            Button {
                if app.isSettingsLocked { app.protectionSheet = .all } else { edit() }
            } label: {
                ActionRow(icon: "circle.grid.2x2.fill", title: budget.isEnabled ? "Tagesbudget · \(budget.dailyLimitMinutes) Min." : "Tagesbudget einrichten",
                          detail: budget.isEnabled ? status : "Mehrere Regeln mit einem Limit verbinden")
            }.buttonStyle(.plain)
            if app.familyControlsStatus == .approved,
               NudgeEngine.canStartChallenge(for: .sharedBudget, config: app.config, state: state) {
                UnlockButton(target: .sharedBudget, minutes: budget.unlockPolicy.extensionMinutes)
            }
        }.paperCard()
    }
}

struct LearningDayCard: View {
    @Environment(AppState.self) private var app
    private var state: DailyRuntimeState { app.runtimeState }
    private var goal: Int { app.config.learningGoal }
    private var minutes: Int { state.learnedMinutes ?? 0 }

    private var detail: String {
        if state.learningTrackingFailed == true { return "Lernzeit konnte nicht erfasst werden. Ziehe zum Aktualisieren nach unten." }
        if let reset = state.learningReset {
            let name = app.config.rules.first { $0.id == reset.ruleID }?.name ?? "eine Regel"
            return "Heute eingelöst für \(name) · +\(reset.minutes) Min."
        }
        guard goal > 0 else { return "Die Lernhürden deiner Regeln bleiben aktiv." }
        if !app.config.rules.contains(where: \.canUseLearningReset) {
            return "Für den Tagesbonus brauchst du eine Regel mit Apps aus der Bildschirmzeit-Auswahl."
        }
        if state.hasLearningCredit(in: app.config) {
            if state.sharedBudgetLimitReached && !state.isSharedBudgetTemporarilyUnlocked() {
                return "Bonus bereit. Ein aufgebrauchtes Tagesbudget gilt weiterhin."
            }
            return "Bonus bereit. Löse ihn bis Mitternacht bei einer gesperrten Lernregel ein."
        }
        return "Noch \(goal - minutes) Min. bis zum einmaligen Tagesbonus."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                SymbolTile(name: state.hasLearningCredit(in: app.config) ? "gift.fill" : "book.fill")
                VStack(alignment: .leading, spacing: 3) {
                    Text("Heute gelernt").font(.subheadline).foregroundStyle(.secondary)
                    Text(minutes >= 15 ? "Mind. \(minutes) Min." : "\(minutes) Min.")
                        .font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                }
                Spacer()
                if goal > 0 {
                    Label("\(goal) Min.", systemImage: minutes >= goal ? "checkmark.circle.fill" : "target")
                        .font(.subheadline.bold()).foregroundStyle(Color.accentColor)
                }
            }
            if goal > 0 {
                ProgressView(value: Double(min(minutes, goal)), total: Double(goal))
                    .accessibilityLabel("Lernziel")
            }
            Text(detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }.paperCard()
    }
}

struct LearningRewardButton: View {
    @Environment(AppState.self) private var app
    let rule: ScreenTimeRule
    @State private var confirm = false

    var body: some View {
        if app.familyControlsStatus == .approved && app.runtimeState.canRedeemLearningCredit(for: rule, in: app.config) {
            Button { confirm = true } label: {
                Label("Lernbonus · +\(rule.learningReward) Min.", systemImage: "gift.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .confirmationDialog("Lernbonus für „\(rule.name)“ nutzen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("+\(rule.learningReward) Min. einlösen") { app.useLearningCredit(for: rule) }
            } message: {
                Text("Du kannst den Bonus heute nur einmal nutzen. Danach gilt wieder die normale Lernhürde. Dein gemeinsames Tagesbudget bleibt bestehen.")
            }
        }
    }
}

struct LearningHurdleProgress: View {
    @Environment(AppState.self) private var app
    let rule: ScreenTimeRule
    var body: some View {
        let minutes = app.runtimeState.learningProgress?[rule.id] ?? 0
        let goal = rule.unlockPolicy.learningRequiredMinutes
        VStack(alignment: .leading, spacing: 7) {
            Label("Seit der Sperre · \(minutes) von \(goal) Min.", systemImage: "book.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
            ProgressView(value: Double(min(minutes, goal)), total: Double(max(1, goal)))
            Text("Danach automatisch +\(rule.unlockPolicy.extensionMinutes) Min.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

private struct LiveTimeRow: View {
    @Environment(AppState.self) private var app
    let rule: ScreenTimeRule
    let estimate: TimeEstimate
    @State private var changing = false

    var body: some View {
        let showing = app.liveRuleID == rule.id
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: Double(estimate.remaining), total: Double(estimate.total))
                .accessibilityLabel("Ungefähre Restzeit")
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("≈ \(estimate.remaining) Min. übrig").font(.headline.monospacedDigit())
                    Text(estimate.isShared ? "Tagesbudget" : estimate.isBonus ? "Bonuszeit" : "Laut Bildschirmzeit")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    changing = true
                    Task {
                        await app.toggleLiveTime(for: rule)
                        changing = false
                    }
                } label: {
                    Label(showing ? "Beenden" : "Live", systemImage: showing ? "stop.fill" : "wave.3.right")
                        .font(.subheadline.bold())
                }.buttonStyle(.bordered).disabled(changing)
                .accessibilityLabel(showing ? "Live-Anzeige beenden" : "Restzeit in der Dynamic Island anzeigen")
            }
        }
    }
}
