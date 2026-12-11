import SwiftUI
import FamilyControls
import NudgeCore

struct RuleEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var rule: ScreenTimeRule
    @State private var selection: FamilyActivitySelection
    @State private var learning: FamilyActivitySelection
    @State private var pickingApps = false
    @State private var pickingLearning = false
    @State private var addingZone = false
    @State private var deleting = false
    @State private var domain = ""
    @State private var showingDomains: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var requesting = false
    @State private var usePlan: Bool
    @State private var periods: [WeekPeriod]
    @State private var editingPeriod: WeekPeriod?
    @State private var permissionError = false
    let isNew: Bool

    init(rule: ScreenTimeRule, isNew: Bool) {
        var initial = rule
        if isNew && initial.adaptiveHurdles == nil { initial.adaptiveHurdles = true }
        _rule = State(initialValue: initial)
        _selection = State(initialValue: rule.selection)
        _learning = State(initialValue: rule.unlockPolicy.learningSelection)
        _showingDomains = State(initialValue: !rule.customDomains.isEmpty)
        _start = State(initialValue: Self.date(rule.timeWindow.startDateComponents))
        _end = State(initialValue: Self.date(rule.timeWindow.endDateComponents))
        _usePlan = State(initialValue: rule.weeklyPlan != nil)
        _periods = State(initialValue: rule.weeklyPlan ?? [])
        self.isNew = isNew
    }

    private static func date(_ time: DateComponents) -> Date {
        Calendar.current.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: .now) ?? .now
    }

    private var draft: ScreenTimeRule {
        var result = rule
        result.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        result.selection = selection
        result.unlockPolicy.learningSelection = learning
        let calendar = Calendar.current
        result.timeWindow.startHour = calendar.component(.hour, from: start)
        result.timeWindow.startMinute = calendar.component(.minute, from: start)
        result.timeWindow.endHour = calendar.component(.hour, from: end)
        result.timeWindow.endMinute = calendar.component(.minute, from: end)
        result.customDomains = rule.normalizedCustomDomains
        if let host = ScreenTimeRule.domain(from: domain), !result.customDomains.contains(host) {
            result.customDomains.append(host)
        }
        if result.name.isEmpty { result.name = result.customDomains.first ?? result.targetSummary }
        result.weeklyPlan = usePlan ? periods : nil
        if !result.periods.contains(where: { $0.limit > 0 }) { result.warningBeforeMinutes = 0 }
        return result
    }

    private var issue: String? {
        let item = draft
        if !domain.isEmpty && ScreenTimeRule.domain(from: domain) == nil { return "Prüfe die Website, z. B. example.org." }
        if !item.hasTargets { return "Wähle mindestens eine App oder Website aus." }
        if !item.hasMeasuredTargets && item.periods.contains(where: { $0.limit > 0 }) {
            return "Für ein Zeitlimit brauchst du die App-Auswahl. Manuell erfasste Websites kannst du sofort sperren."
        }
        let window = item.timeWindow
        if usePlan, let issue = WeekPeriod.issue(in: periods) { return issue }
        if !usePlan && window.enabled {
            let duration = ((window.endHour - window.startHour) * 60 + window.endMinute - window.startMinute + 1440) % 1440
            if duration < 15 { return "Wähle mindestens 15 Minuten oder schalte das Zeitfenster aus." }
        }
        if item.unlockPolicy.allowUnlock {
            if item.unlockPolicy.allowLearningApp {
                if !item.unlockPolicy.hasLearningApps { return "Wähle eine Lern-App aus." }
                if !selection.applicationTokens.isDisjoint(with: learning.applicationTokens)
                    || !selection.categoryTokens.isDisjoint(with: learning.categoryTokens)
                    || !selection.webDomainTokens.isDisjoint(with: learning.webDomainTokens) {
                    return "Deine Lern-App darf nicht gleichzeitig gesperrt sein."
                }
            }
            if !item.unlockPolicy.hasAvailableChallenge(in: appState.config) {
                return "Wähle eine eingerichtete Hürde oder schalte Verlängerungen aus."
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        SymbolTile(name: rule.symbol)
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Name der Regel", text: $rule.name).font(.headline)
                            Text(usePlan ? "Wochenplan · \(periods.count) Zeiträume" : draft.limitLabel + " · " + draft.timeWindow.formattedRange)
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 4)
                    if !isNew || !rule.isEnabled { Toggle("Regel aktiv", isOn: $rule.isEnabled) }
                }
                targets
                schedule
                limits
                unlock
                if !isNew {
                    Section {
                        Button("Regel löschen", role: .destructive) { deleting = true }
                    }
                }
            }
            .nudgeForm()
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                if let issue {
                    Label(issue, systemImage: "info.circle")
                        .font(.footnote.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 22).padding(.vertical, 12).background(.regularMaterial)
                }
            }
            .navigationTitle(isNew ? "Neue Regel" : "Regel bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        appState.upsertRule(draft)
                        dismiss()
                    }.disabled(issue != nil)
                }
            }
            .familyActivityPicker(isPresented: $pickingApps, selection: $selection)
            .familyActivityPicker(isPresented: $pickingLearning, selection: $learning)
            .sheet(item: $editingPeriod) { period in
                PeriodEditor(period: period, otherPeriods: periods.filter { $0.id != period.id }) { saved in
                    if let index = periods.firstIndex(where: { $0.id == saved.id }) { periods[index] = saved }
                    else { periods.append(saved) }
                }
            }
            .sheet(isPresented: $addingZone) {
                ZoneEditorView(zone: nil, defaultLocation: appState.locationManager.lastLocation) { rule.zoneID = $0 }
            }
            .confirmationDialog("„\(rule.name)“ löschen?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Regel löschen", role: .destructive) { appState.deleteRule(rule); dismiss() }
            }
        }
    }

    private var targets: some View {
        Section("Apps & Websites") {
            if appState.familyControlsStatus == .approved {
                pickerButton("Apps auswählen", value: selection) { pickingApps = true }
            } else {
                Button {
                    if appState.familyControlsStatus == .denied {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } else {
                        requesting = true
                        Task {
                            await appState.requestFamilyControlsAuthorization()
                            requesting = false
                            permissionError = appState.familyControlsStatus != .approved
                            if !permissionError { pickingApps = true }
                        }
                    }
                } label: {
                    Label(appState.familyControlsStatus == .denied ? "Einstellungen öffnen" : "Bildschirmzeit erlauben",
                          systemImage: "hourglass")
                }.disabled(requesting)
                Text(permissionError ? "Die Freigabe hat nicht geklappt. Prüfe Bildschirmzeit in den iPhone-Einstellungen." :
                        "Mit dieser Freigabe kannst du Apps auswählen und sperren.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            DisclosureGroup("Website manuell ergänzen", isExpanded: $showingDomains) {
                ForEach(rule.customDomains, id: \.self) { host in
                    HStack {
                        Text(host)
                        Spacer()
                        Button(role: .destructive) { rule.customDomains.removeAll { $0 == host } } label: {
                            Image(systemName: "minus.circle.fill")
                        }.buttonStyle(.borderless).accessibilityLabel("\(host) entfernen")
                    }
                }
                HStack {
                    TextField("example.org", text: $domain).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().keyboardType(.URL).onSubmit(addDomain)
                    Button(action: addDomain) { Image(systemName: "plus.circle.fill").font(.title2) }
                        .buttonStyle(.borderless).disabled(ScreenTimeRule.domain(from: domain) == nil)
                        .accessibilityLabel("Website hinzufügen")
                }
                Text("Diese Seiten werden mitgesperrt. Ihre Nutzung zählt nicht zum Limit.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func addDomain() {
        guard let host = ScreenTimeRule.domain(from: domain) else { return }
        if !rule.normalizedCustomDomains.contains(host) { rule.customDomains.append(host) }
        domain = ""
    }

    private func pickerButton(_ title: String, value: FamilyActivitySelection, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: "square.grid.2x2")
                Spacer()
                let count = value.applicationTokens.count + value.categoryTokens.count + value.webDomainTokens.count
                if count > 0 { Text("\(count)").monospacedDigit().foregroundStyle(.secondary) }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
            }
        }
    }

    private var limits: some View {
        Section {
            if !usePlan {
                Picker("Nutzungszeit", selection: $rule.dailyLimitMinutes) {
                    minuteOptions
                }
                .onChange(of: rule.dailyLimitMinutes) { _, value in
                    if rule.warningBeforeMinutes >= value { rule.warningBeforeMinutes = 0 }
                }
            }
            if draft.periods.contains(where: { $0.limit > 0 }) {
                Picker("Vorwarnung", selection: $rule.warningBeforeMinutes) {
                    Text("Aus").tag(0)
                    ForEach([2, 3, 5, 10].filter { usePlan || $0 < rule.dailyLimitMinutes }, id: \.self) {
                        Text("\($0) Min. vorher").tag($0)
                    }
                }
            }
            Toggle("Zum Tagesbudget zählen", isOn: $rule.includeInSharedBudget)
        } header: {
            Text(usePlan ? "Budget & Hinweise" : "Tageslimit")
        } footer: {
            if usePlan && rule.includeInSharedBudget {
                Text("Das gemeinsame Budget kann auch frühere Nutzung am selben Tag berücksichtigen. Schalte es für reine Abendlimits aus.")
            }
        }
    }

    private var minuteOptions: some View {
        Group {
            Text("Sofort sperren").tag(0)
            ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120, 150, 180], id: \.self) { Text("\($0) Min.").tag($0) }
        }
    }

    @ViewBuilder private var schedule: some View {
        Section("Ort & Zeit") {
            if !appState.config.zones.isEmpty {
                Picker("Ort", selection: $rule.zoneID) {
                    Text("Überall").tag(UUID?.none)
                    ForEach(appState.config.zones) { zone in
                        Label(zone.name, systemImage: zone.symbol).tag(Optional(zone.id))
                    }
                }
            }
            Button { addingZone = true } label: { Label("Ort hinzufügen", systemImage: "mappin.and.ellipse") }
            Picker("Zeitplan", selection: $usePlan) {
                Text("Täglich").tag(false)
                Text("Wochenplan").tag(true)
            }.pickerStyle(.segmented)
            .onChange(of: usePlan) { _, enabled in
                if enabled && periods.isEmpty {
                    if rule.timeWindow.enabled || !isNew {
                        periods = [WeekPeriod(weekdays: Set(1...7), window: draft.timeWindow, limit: rule.dailyLimitMinutes)]
                    } else {
                        periods = [WeekPeriod(limit: rule.dailyLimitMinutes)]
                    }
                    if isNew || !appState.config.sharedBudget.isEnabled { rule.includeInSharedBudget = false }
                }
            }
            if !usePlan {
                Toggle("Zeitfenster", isOn: $rule.timeWindow.enabled)
                if rule.timeWindow.enabled {
                    DatePicker("Von", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker(end < start ? "Bis zum Folgetag" : "Bis", selection: $end, displayedComponents: .hourAndMinute)
                }
            }
        }
        if usePlan {
            Section {
                ForEach(periods) { period in
                    Button { editingPeriod = period } label: {
                        ActionRow(icon: period.limit == 0 ? "lock.fill" : "hourglass", title: period.dayLabel,
                                  detail: period.summary, tint: period.limit == 0 ? .ember : .accentColor)
                    }.buttonStyle(.plain)
                    .swipeActions(edge: .leading) {
                        Button("Kopieren", systemImage: "doc.on.doc") {
                            var copy = period
                            copy.id = UUID()
                            copy.weekdays = Set(1...7).subtracting(period.weekdays)
                            editingPeriod = copy
                        }.tint(Color.accentColor)
                    }
                    .swipeActions {
                        Button("Löschen", role: .destructive) { periods.removeAll { $0.id == period.id } }
                    }
                }
                Button {
                    let days: Set<Int> = periods.contains { $0.weekdays.contains(7) } ? Set(2...6) : [1, 7]
                    editingPeriod = WeekPeriod(weekdays: days, limit: days.contains(7) ? 60 : 30)
                } label: { Label("Zeitraum hinzufügen", systemImage: "plus.circle.fill") }
            } header: { Text("Zeiträume") } footer: {
                Text("Außerhalb dieser Zeiten ist die Nutzung frei. Pro Zeitraum teilen sich alle ausgewählten Apps und Websites ein Limit. Zum Kopieren nach rechts wischen, zum Löschen nach links.")
            }
        }
    }

    private var unlock: some View {
        Section {
            Toggle("Verlängerung erlauben", isOn: $rule.unlockPolicy.allowUnlock)
            if rule.unlockPolicy.allowUnlock {
                Picker("Bonuszeit", selection: $rule.unlockPolicy.extensionMinutes) {
                    ForEach([5, 10, 15, 20, 30], id: \.self) { Text("+\($0) Min.").tag($0) }
                }
                Picker("Hürden pro Tag", selection: $rule.unlockPolicy.maxExtensionsPerDay) {
                    Text("Unbegrenzt").tag(Int?.none)
                    ForEach(1...15, id: \.self) { Text("\($0)×").tag(Optional($0)) }
                }
                Toggle("Schnelle Wiederholung erkennen", isOn: Binding(
                    get: { rule.adaptiveHurdles == true }, set: { rule.adaptiveHurdles = $0 }))
                if rule.adaptiveHurdles == true {
                    Text("Innerhalb von 10 Minuten nach einer Verlängerung wird die nächste Hürde schwerer und der Bonus etwas kürzer. Nach 30 Minuten Pause startest du wieder bei Stufe 1.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Picker("Wartezeit nach Verlängerung", selection: Binding(
                    get: { rule.cooldownMinutes ?? 0 }, set: { rule.cooldownMinutes = $0 })) {
                    Text("Aus").tag(0)
                    ForEach([2, 5, 10, 15], id: \.self) { Text("\($0) Min.").tag($0) }
                }
                DisclosureGroup("Hürden auswählen") {
                    Toggle("Zeichencode", isOn: $rule.unlockPolicy.allowCode)
                    Toggle("Emoji-Suche", isOn: $rule.unlockPolicy.allowEmojiCode)
                    Toggle("QR-Code", isOn: $rule.unlockPolicy.allowQR)
                    Toggle("NFC-Tag", isOn: $rule.unlockPolicy.allowNFC)
                    if rule.unlockPolicy.allowNFC {
                        if appState.config.nfcTags.isEmpty {
                            Text("NFC wird erst nach dem Anlernen eines Tags verwendet.").font(.footnote)
                        } else {
                            NavigationLink("Erlaubte Tags") {
                                NFCTagSelectionView(selectedTagIDs: $rule.unlockPolicy.allowedNFCTagIDs)
                            }
                        }
                    }
                }
                Toggle("Zeit durch Lernen verdienen", isOn: $rule.unlockPolicy.allowLearningApp)
                if rule.unlockPolicy.allowLearningApp {
                    pickerButton("Lern-Apps wählen", value: learning) { pickingLearning = true }
                        .disabled(appState.familyControlsStatus != .approved)
                    Picker("Lernzeit ab Sperre", selection: $rule.unlockPolicy.learningRequiredMinutes) {
                        ForEach([1, 2, 5, 10, 15, 20, 30], id: \.self) { Text("\($0) Min.").tag($0) }
                    }
                    Text("Für diese Hürde zählt nur neue Lernzeit ab der Sperre. Für den Tagesbonus unter „Regeln“ zählt auch, was du vorher gelernt hast.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: { Text("Freischalten") }
    }
}

private struct NFCTagSelectionView: View {
    @Environment(AppState.self) private var appState
    @Binding var selectedTagIDs: [UUID]

    var body: some View {
        List {
            Section {
                Button {
                    selectedTagIDs = []
                } label: {
                    HStack {
                        Text("Alle gespeicherten NFC-Tags erlauben")
                            .foregroundStyle(.primary)
                        Spacer()
                        if selectedTagIDs.isEmpty {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }

            Section("Oder bestimmte Tags wählen (z. B. nur Zuhause)") {
                ForEach(appState.config.nfcTags) { tag in
                    let isSelected = selectedTagIDs.contains(tag.id)
                    Button {
                        if isSelected {
                            selectedTagIDs.removeAll { $0 == tag.id }
                        } else {
                            selectedTagIDs.append(tag.id)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(tag.name).foregroundStyle(.primary)
                                if let zoneName = appState.config.zones.first(where: { $0.id == tag.zoneID })?.name {
                                    Text(zoneName).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("NFC-Tags für Regel")
    }
}

private struct PeriodEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var period: WeekPeriod
    let otherPeriods: [WeekPeriod]
    let save: (WeekPeriod) -> Void
    private let days = [2,3,4,5,6,7,1]
    private var issue: String? { WeekPeriod.issue(in: otherPeriods + [period]) }
    private func time(_ start: Bool) -> Binding<Date> {
        Binding {
            let w = period.window
            return Calendar.current.date(bySettingHour: start ? w.startHour : w.endHour,
                                          minute: start ? w.startMinute : w.endMinute, second: 0, of: .now) ?? .now
        } set: { date in
            let hour = Calendar.current.component(.hour, from: date)
            let minute = Calendar.current.component(.minute, from: date)
            if start {
                period.window.startHour = hour
                period.window.startMinute = minute
            } else {
                period.window.endHour = hour
                period.window.endMinute = minute
            }
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Wochentage") {
                    HStack(spacing: 4) {
                        ForEach(days, id: \.self) { day in
                            let on = period.weekdays.contains(day)
                            Button {
                                if on { period.weekdays.remove(day) } else { period.weekdays.insert(day) }
                            } label: {
                                Text(["So","Mo","Di","Mi","Do","Fr","Sa"][day - 1])
                                    .font(.subheadline.bold()).minimumScaleFactor(0.65)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(on ? Color.white : .primary)
                                    .background(on ? Color.lagoon : Color.secondary.opacity(0.1), in: Capsule())
                            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    HStack {
                        Button("Mo–Fr") { period.weekdays = Set(2...6) }
                        Spacer()
                        Button("Sa–So") { period.weekdays = [1, 7] }
                        Spacer()
                        Button("Alle") { period.weekdays = Set(1...7) }
                    }.buttonStyle(.borderless)
                }
                Section {
                    Toggle("Ganztägig", isOn: Binding(get: { !period.window.enabled }, set: { period.window.enabled = !$0 }))
                    if period.window.enabled {
                        DatePicker("Von", selection: time(true), displayedComponents: .hourAndMinute)
                        DatePicker(period.overnight ? "Bis zum Folgetag" : "Bis", selection: time(false), displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if period.overnight { Text("Der gewählte Tag bestimmt, wann die Nacht beginnt.") }
                }
                Section {
                    Picker("Nutzungszeit", selection: $period.limit) {
                        Text("Sofort sperren").tag(0)
                        ForEach([5,10,15,20,30,45,60,90,120,150,180], id: \.self) { Text("\($0) Min.").tag($0) }
                    }
                    Toggle("Keine Freischaltung", isOn: $period.strict)
                } footer: {
                    Text("Bei „Keine Freischaltung“ bleiben auch Lernboni für diesen Zeitraum aus.")
                }
                if let issue { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(Color.ember) }
            }
            .nudgeForm().navigationTitle("Zeitraum").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { save(period); dismiss() }.disabled(issue != nil)
                }
            }
        }
    }
}
