import SwiftUI
import NudgeCore

struct ChallengesAndZonesView: View {
    @Environment(AppState.self) private var appState

    @State private var editingZone: LocationZone?
    @State private var isCreatingZone = false
    @State private var nfcScanner = NFCScannerService()
    @State private var pendingScannedTagID: String?
    @State private var newTagName = ""
    @State private var newTagZoneID: UUID?
    @State private var showTagNamingSheet = false
    @State private var showQRCodeSheet = false
    @State private var showCustomQRScanner = false
    @State private var showPermissions = false
    @State private var replaceQR = false
    @State private var showGrayscaleTip = false
    @State private var scanErrorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { showPermissions = true } label: {
                        ActionRow(icon: "gearshape.fill", title: "Freigaben", detail: "Bildschirmzeit, Hinweise & Standort")
                    }.buttonStyle(.plain)
                    Button { appState.protectionSheet = .all } label: {
                        ActionRow(icon: appState.isSettingsLocked ? "lock.fill" : "lock.open.fill",
                                  title: "Komplettsperre",
                                  detail: appState.isSettingsLocked ? "Noch \(appState.config.settingsLock.remainingDescription())" : "Änderungen für 12 Stunden bis 7 Tage sperren",
                                  tint: .ember)
                    }.buttonStyle(.plain)
                }

                Section {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Tippe unter „Heute“ bei einer aktiven Regel auf „Live“. Die Restzeit erscheint auf dem Sperrbildschirm und in der Dynamic Island.")
                            Text("Die Anzeige folgt der von iOS gemeldeten Nutzung. Sie kann etwas nachlaufen und bleibt beim App-Wechsel sichtbar.")
                            Text("Automatisch ein- und ausblenden").font(.headline)
                            Text("1. Öffne Kurzbefehle → Automation → + → App. Wähle die Apps der Regel und „Wird geöffnet“.")
                            Text("2. Wähle „Sofort ausführen“ und die Nudge-Aktion „Restzeit anzeigen“. Wähle die passende Regel.")
                            Text("3. Erstelle eine zweite Automation für „Wird geschlossen“ mit „Restzeit ausblenden“ und derselben Regel.")
                            Text("Die Automationen gelten für Apps. Einzelne Webseiten lösen sie nicht aus.")
                        }.font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 8)
                    } label: {
                        Label("Restzeit in der Dynamic Island", systemImage: "hourglass")
                    }
                }

                // MARK: Location Zones
                Section {
                    ForEach(appState.config.zones) { zone in
                        let isInside = appState.runtimeState.activeZoneIDs.contains(zone.id)
                        Button {
                            if appState.isSettingsLocked {
                                appState.protectionSheet = .all
                            } else if let protected = appState.protectedRules.first(where: { $0.zoneID == zone.id }) {
                                appState.protectionSheet = .rule(protected.id)
                            } else {
                                editingZone = zone
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: zone.symbol)
                                    .foregroundStyle(isInside ? Color.accentColor : .secondary)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(zone.name)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text("Radius \(Int(zone.radiusMeters)) m · \(isInside ? "Aktuell hier" : "Außerhalb")")
                                        .font(.caption)
                                        .foregroundStyle(isInside ? .green : .secondary)
                                }
                                Spacer()
                                Image(systemName: appState.protectedRules.contains { $0.zoneID == zone.id } ? "lock.fill" : "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.protectionSheet = .all
                        } else {
                            appState.locationManager.requestOneTimeLocation()
                            isCreatingZone = true
                        }
                    } label: {
                        Label("Ort hinzufügen", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Orte")
                }

                // MARK: NFC Tags
                Section {
                    ForEach(appState.config.nfcTags) { tag in
                        HStack {
                            Image(systemName: "wave.3.right.circle.fill")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tag.name).font(.headline)
                                Text(tagSubtitle(tag))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        guard !appState.isSettingsLocked else {
                            appState.protectionSheet = .all
                            return
                        }
                        let tags = offsets.map { appState.config.nfcTags[$0] }
                        for tag in tags {
                            if let protected = appState.tagProtection(for: tag.id) {
                                appState.protectionSheet = .rule(protected.id)
                                return
                            }
                        }
                        for tag in tags {
                            appState.deleteNFCTag(tag)
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.protectionSheet = .all
                        } else {
                            scanNewNFCTag()
                        }
                    } label: {
                        Label("Neuen NFC-Tag anlernen", systemImage: "sensor.tag.radiowaves.forward.fill")
                    }
                } header: {
                    Text("NFC-Tags")
                } footer: {
                    Text("Lege einen Tag in den Flur. Dann musst du zum Freischalten aufstehen.")
                }

                // MARK: QR Code
                Section {
                    Button {
                        showQRCodeSheet = true
                    } label: {
                        Label("QR-Code anzeigen und teilen", systemImage: "qrcode")
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.protectionSheet = .all
                        } else if let protected = appState.qrProtection {
                            appState.protectionSheet = .rule(protected.id)
                        } else {
                            showCustomQRScanner = true
                        }
                    } label: {
                        Label("Anderen QR-Code scannen", systemImage: appState.qrProtection == nil ? "qrcode.viewfinder" : "lock.fill")
                    }
                } header: {
                    Text("QR-Code-Hürde")
                } footer: {
                    Text("Drucke deinen Code aus oder verwende einen QR-Code, den du schon hast.")
                }

                // MARK: Test Challenges
                Section {
                    Button {
                        appState.startTestChallenge(kind: .nastyCode)
                    } label: {
                        Label("Fiesen Code testen (Stufe 1)", systemImage: "keyboard")
                    }

                    Button {
                        appState.startTestChallenge(kind: .emojiCode)
                    } label: {
                        Label("Emoji-Suche testen (Stufe 2)", systemImage: "face.smiling")
                    }

                    if !appState.config.nfcTags.isEmpty {
                        Button {
                            appState.startTestChallenge(kind: .nfcTag)
                        } label: {
                            Label("NFC-Hürde testen", systemImage: "wave.3.right")
                        }
                    }

                    Button {
                        appState.startTestChallenge(kind: .qrCode)
                    } label: {
                        Label("QR-Hürde testen", systemImage: "qrcode.viewfinder")
                    }
                } header: {
                    Text("Hürden ausprobieren")
                }

                // MARK: Grayscale Tip
                Section {
                    DisclosureGroup("Tipp: Display schwarz-weiß schalten", isExpanded: $showGrayscaleTip) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("iOS erlaubt Apps leider nicht, den Farbfilter direkt umzuschalten. Du kannst es aber in 30 Sekunden per Apple-Kurzbefehl koppeln:")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("1. App „Kurzbefehle“ öffnen → Tab „Automation“ → „+“\n2. Auslöser: „App“ (z. B. YouTube / X wird geöffnet) oder „Ankunft Zuhause“\n3. Aktion: „Farbfilter festlegen“ → Ein (und beim Schließen wieder Aus)")
                                .font(.caption)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Optionaler Bonus")
                }
            }
            .nudgeForm()
            .navigationTitle("Einrichtung")
            .sheet(isPresented: $showPermissions) { PermissionsView() }
            .sheet(item: $editingZone) { zone in
                ZoneEditorView(zone: zone, defaultLocation: appState.locationManager.lastLocation)
            }
            .sheet(isPresented: $isCreatingZone) {
                ZoneEditorView(zone: nil, defaultLocation: appState.locationManager.lastLocation)
            }
            .sheet(isPresented: $showTagNamingSheet) {
                tagNamingSheet
            }
            .sheet(isPresented: $showQRCodeSheet) {
                qrPreviewSheet
            }
            .sheet(isPresented: $showCustomQRScanner) {
                QRScannerSheet(
                    title: "QR-Code einlernen",
                    subtitle: "Scanne einen beliebigen QR-Code, der ab jetzt als deine Hürde gilt."
                ) { scannedValue in
                    var qr = appState.config.qrConfig
                    qr.secretCode = scannedValue
                    qr.label = "Eingelernter QR-Code"
                    appState.updateQRConfig(qr)
                    appState.statusBannerMessage = "QR-Code gespeichert!"
                }
            }
            .alert("NFC-Hinweis", isPresented: Binding(
                get: { scanErrorMessage != nil },
                set: { if !$0 { scanErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(scanErrorMessage ?? "")
            }
        }
    }

    private func tagSubtitle(_ tag: RegisteredNFCTag) -> String {
        var parts: [String] = []
        if let zoneName = appState.config.zones.first(where: { $0.id == tag.zoneID })?.name {
            parts.append(zoneName)
        }
        parts.append("ID: \(tag.tagIdentifier.suffix(11))")
        return parts.joined(separator: " · ")
    }

    private func scanNewNFCTag() {
        Task {
            do {
                let tagID = try await nfcScanner.scanTag(
                    prompt: "Halte deinen neuen NFC-Tag an die Oberkante deines iPhones."
                )
                if let existing = appState.config.nfcTags.first(where: { $0.tagIdentifier == tagID }) {
                    scanErrorMessage = "Dieser Tag ist bereits als „\(existing.name)“ gespeichert."
                    return
                }
                pendingScannedTagID = tagID
                newTagName = ""
                newTagZoneID = appState.config.zones.first?.id
                showTagNamingSheet = true
            } catch NFCScanError.cancelled {
                // User cancelled intentionally
            } catch {
                scanErrorMessage = error.localizedDescription
            }
        }
    }

    private var tagNamingSheet: some View {
        NavigationStack {
            Form {
                Section("NFC-Tag erkannt!") {
                    TextField("Name (z. B. Flur, Küche, Schreibtisch)", text: $newTagName)

                    Picker("Ort (optional)", selection: $newTagZoneID) {
                        Text("Kein bestimmter Ort").tag(UUID?.none)
                        ForEach(appState.config.zones) { zone in
                            Label(zone.name, systemImage: zone.symbol).tag(Optional(zone.id))
                        }
                    }
                }

                if let id = pendingScannedTagID {
                    Section("Tag-Kennung") {
                        Text(id)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Tag benennen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { showTagNamingSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Speichern") {
                        if let tagID = pendingScannedTagID {
                            let name = newTagName.trimmingCharacters(in: .whitespacesAndNewlines)
                            let tag = RegisteredNFCTag(
                                name: name.isEmpty ? "NFC-Tag \(appState.config.nfcTags.count + 1)" : name,
                                tagIdentifier: tagID,
                                zoneID: newTagZoneID
                            )
                            appState.addNFCTag(tag)
                            appState.statusBannerMessage = "NFC-Tag „\(tag.name)“ gespeichert!"
                        }
                        showTagNamingSheet = false
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var qrPreviewSheet: some View {
        let qrImage = QRCodeGenerator.makeUIImage(from: appState.config.qrConfig.secretCode, size: 320)

        return NavigationStack {
            VStack(spacing: 20) {
                if let qrImage {
                    Image(uiImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 240, height: 240)
                        .padding(16)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .shadow(radius: 4)

                    ShareLink(
                        item: Image(uiImage: qrImage),
                        preview: SharePreview("Nudge QR-Code", image: Image(uiImage: qrImage))
                    ) {
                        Label("Teilen / Drucken", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal)
                }

                Text("Drucke diesen Code aus und klebe ihn z. B. an die Zimmertür oder ins Arbeitszimmer.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                if !appState.isSettingsLocked && appState.qrProtection == nil {
                    Button("Neuen QR-Code erzeugen") { replaceQR = true }
                    .confirmationDialog("Dein bisheriger Code funktioniert danach nicht mehr.", isPresented: $replaceQR, titleVisibility: .visible) {
                        Button("Code ersetzen", role: .destructive) { appState.updateQRConfig(QRUnlockConfig()) }
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }

                Spacer()
            }
            .padding(.top, 24)
            .navigationTitle("Dein QR-Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { showQRCodeSheet = false }
                }
            }
        }
        .presentationDetents([.large])
    }
}
