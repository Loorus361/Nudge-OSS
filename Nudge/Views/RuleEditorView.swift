import SwiftUI
import FamilyControls
import NudgeCore

struct RuleEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var rule: ScreenTimeRule
    @State private var selection: FamilyActivitySelection
    @State private var learningSelection: FamilyActivitySelection
    @State private var showActivityPicker = false
    @State private var showLearningPicker = false
    @State private var newDomainText = ""
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var limitMaxExtensions: Bool

    let isNew: Bool

    init(rule: ScreenTimeRule, isNew: Bool) {
        self._rule = State(initialValue: rule)
        self._selection = State(initialValue: rule.selection)
        self._learningSelection = State(initialValue: rule.unlockPolicy.learningSelection)
        self._startDate = State(initialValue: Self.dateFrom(hour: rule.timeWindow.startHour, minute: rule.timeWindow.startMinute))
        self._endDate = State(initialValue: Self.dateFrom(hour: rule.timeWindow.endHour, minute: rule.timeWindow.endMinute))
        self._limitMaxExtensions = State(initialValue: rule.unlockPolicy.maxExtensionsPerDay != nil)
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name & Status") {
                    TextField("z. B. Zuhause – YouTube & X", text: $rule.name)
                    Toggle("Regel aktiv", isOn: $rule.isEnabled)
                }

                Section {
                    Button {
                        showActivityPicker = true
                    } label: {
                        HStack {
                            Label("Apps & Websites auswählen", systemImage: "apps.iphone")
                            Spacer()
                            Text(selectionSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    ForEach(rule.customDomains, id: \.self) { domain in
                        HStack {
                            Image(systemName: "globe")
                                .foregroundStyle(.secondary)
                            Text(domain)
                            Spacer()
                            Button(role: .destructive) {
                                rule.customDomains.removeAll { $0 == domain }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        TextField("Website ergänzen (z. B. x.com)", text: $newDomainText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                        Button("Hinzufügen") {
                            let cleaned = newDomainText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            if !cleaned.isEmpty && !rule.customDomains.contains(cleaned) {
                                rule.customDomains.append(cleaned)
                            }
                            newDomainText = ""
                        }
                        .disabled(newDomainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("Betroffene Apps & Websites")
                } footer: {
                    Text("Über „Apps & Websites auswählen“ kannst du Apps wie YouTube oder X direkt wählen. Zusätzliche Domains sperren diese Seiten auch im Browser.")
                }

                Section("Standort & Uhrzeit") {
                    Picker("Ort", selection: $rule.zoneID) {
                        Text("Überall").tag(UUID?.none)
                        ForEach(appState.config.zones) { zone in
                            Label(zone.name, systemImage: zone.symbol).tag(Optional(zone.id))
                        }
                    }

                    if appState.config.zones.isEmpty {
                        Text("Tipp: Lege unter „Hürden & Orte“ Orte wie Zuhause oder Arbeit an.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Toggle("Nur zu bestimmten Uhrzeiten", isOn: $rule.timeWindow.enabled)
                    if rule.timeWindow.enabled {
                        DatePicker("Von", selection: $startDate, displayedComponents: .hourAndMinute)
                        DatePicker("Bis", selection: $endDate, displayedComponents: .hourAndMinute)
                    }
                }

                Section {
                    Picker("Tageslimit", selection: $rule.dailyLimitMinutes) {
                        Text("Sofort gesperrt (0 Min.)").tag(0)
                        ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { min in
                            Text("\(min) Minuten / Tag").tag(min)
                        }
                    }

                    if rule.dailyLimitMinutes > 0 {
                        Picker("Vorwarnung per Push", selection: $rule.warningBeforeMinutes) {
                            Text("Aus").tag(0)
                            ForEach([2, 3, 5, 10].filter { $0 < rule.dailyLimitMinutes }, id: \.self) { min in
                                Text("\(min) Min. vorher").tag(min)
                            }
                        }
                    }

                    Toggle("Zählt ins gemeinsame Tagesbudget", isOn: $rule.includeInSharedBudget)
                } header: {
                    Text("Limit & Vorwarnung")
                }

                Section {
                    Toggle("Verlängerung über Hürde erlauben", isOn: $rule.unlockPolicy.allowUnlock)

                    if rule.unlockPolicy.allowUnlock {
                        Picker("Zeit pro Verlängerung", selection: $rule.unlockPolicy.extensionMinutes) {
                            ForEach([5, 10, 15, 20, 30], id: \.self) { min in
                                Text("+\(min) Minuten").tag(min)
                            }
                        }

                        Toggle("Maximale Verlängerungen pro Tag", isOn: $limitMaxExtensions)
                        if limitMaxExtensions {
                            Stepper(
                                "Max. \(rule.unlockPolicy.maxExtensionsPerDay ?? 3)x pro Tag",
                                value: Binding(
                                    get: { rule.unlockPolicy.maxExtensionsPerDay ?? 3 },
                                    set: { rule.unlockPolicy.maxExtensionsPerDay = $0 }
                                ),
                                in: 1...15
                            )
                        }

                        Toggle("Fieser Zeichen-Code (Stufe 1)", isOn: $rule.unlockPolicy.allowCode)
                        Toggle("Emoji-Suche + Zeichen (Stufe 2)", isOn: $rule.unlockPolicy.allowEmojiCode)
                        Toggle("NFC-Tag scannen (ab Stufe 3)", isOn: $rule.unlockPolicy.allowNFC)
                        Toggle("QR-Code scannen (ab Stufe 3)", isOn: $rule.unlockPolicy.allowQR)
                        Toggle("Lernzeit (z. B. Koreanisch-App)", isOn: $rule.unlockPolicy.allowLearningApp)

                        if rule.unlockPolicy.allowLearningApp {
                            Button {
                                showLearningPicker = true
                            } label: {
                                HStack {
                                    Label("Lern-App(s) wählen", systemImage: "sparkles")
                                    Spacer()
                                    Text(learningSelectionSummary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Picker("Benötigte Lernzeit", selection: $rule.unlockPolicy.learningRequiredMinutes) {
                                ForEach([1, 2, 5, 10, 15, 20, 30], id: \.self) { min in
                                    Text("\(min) Min. lernen").tag(min)
                                }
                            }
                        }

                        if rule.unlockPolicy.allowNFC && !appState.config.nfcTags.isEmpty {
                            NavigationLink {
                                NFCTagSelectionView(selectedTagIDs: $rule.unlockPolicy.allowedNFCTagIDs)
                            } label: {
                                HStack {
                                    Text("Erlaubte NFC-Tags")
                                    Spacer()
                                    Text(rule.unlockPolicy.allowedNFCTagIDs.isEmpty
                                         ? "Alle"
                                         : "\(rule.unlockPolicy.allowedNFCTagIDs.count) gewählt")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Freischalt-Hürde (Nudging)")
                } footer: {
                    Text("Wenn aktiviert: Die ersten beiden Verlängerungen sind fiese Codes & Emoji-Suche; danach mischt Nudge zufällig NFC-Tags, QR-Code und immer längere Codes. Für die Arbeit einfach deaktivieren.")
                }

                if !isNew {
                    Section {
                        Button("Regel löschen", role: .destructive) {
                            appState.deleteRule(rule)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "Neue Regel" : "Regel bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        save()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .familyActivityPicker(isPresented: $showActivityPicker, selection: $selection)
            .familyActivityPicker(isPresented: $showLearningPicker, selection: $learningSelection)
            .onChange(of: limitMaxExtensions) { _, newValue in
                if newValue && rule.unlockPolicy.maxExtensionsPerDay == nil {
                    rule.unlockPolicy.maxExtensionsPerDay = 3
                } else if !newValue {
                    rule.unlockPolicy.maxExtensionsPerDay = nil
                }
            }
        }
    }

    private var selectionSummary: String {
        var temp = rule
        temp.selection = selection
        return temp.targetSummary
    }

    private var learningSelectionSummary: String {
        let count = learningSelection.applicationTokens.count
            + learningSelection.categoryTokens.count
            + learningSelection.webDomainTokens.count
        return count == 0 ? "Noch nichts gewählt" : "\(count) gewählt"
    }

    private func save() {
        var finalRule = rule
        if finalRule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalRule.name = "Bildschirmzeit-Regel"
        }
        finalRule.selection = selection
        finalRule.unlockPolicy.learningSelection = learningSelection

        let cal = Calendar.current
        let startComps = cal.dateComponents([.hour, .minute], from: startDate)
        let endComps = cal.dateComponents([.hour, .minute], from: endDate)
        finalRule.timeWindow.startHour = startComps.hour ?? 18
        finalRule.timeWindow.startMinute = startComps.minute ?? 0
        finalRule.timeWindow.endHour = endComps.hour ?? 23
        finalRule.timeWindow.endMinute = endComps.minute ?? 30

        if finalRule.dailyLimitMinutes == 0 || finalRule.warningBeforeMinutes >= finalRule.dailyLimitMinutes {
            finalRule.warningBeforeMinutes = 0
        }

        appState.upsertRule(finalRule)
    }

    private static func dateFrom(hour: Int, minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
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
