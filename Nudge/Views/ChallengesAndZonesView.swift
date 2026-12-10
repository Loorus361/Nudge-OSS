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
    @State private var showGrayscaleTip = false
    @State private var scanErrorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                // MARK: Location Zones
                Section {
                    ForEach(appState.config.zones) { zone in
                        let isInside = appState.runtimeState.activeZoneIDs.contains(zone.id)
                        Button {
                            if appState.isSettingsLocked {
                                appState.showSettingsLockSheet = true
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
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            appState.locationManager.requestOneTimeLocation()
                            isCreatingZone = true
                        }
                    } label: {
                        Label("Ort hinzufügen (z. B. Zuhause, Arbeit)", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Orte (Standort-Zonen)")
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
                            appState.showSettingsLockSheet = true
                            return
                        }
                        for index in offsets {
                            appState.deleteNFCTag(appState.config.nfcTags[index])
                        }
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            scanNewNFCTag()
                        }
                    } label: {
                        Label("Neuen NFC-Tag anlernen", systemImage: "sensor.tag.radiowaves.forward.fill")
                    }
                } header: {
                    Text("NFC-Tags")
                } footer: {
                    Text("Funktioniert mit jedem beliebigen NFC-Sticker oder -Tag. Leg einen z. B. in den Flur oder ins Bad, damit du zum Freischalten aufstehen musst.")
                }

                // MARK: QR Code
                Section {
                    Button {
                        showQRCodeSheet = true
                    } label: {
                        Label("Meinen QR-Code anzeigen / drucken", systemImage: "qrcode")
                    }

                    Button {
                        if appState.isSettingsLocked {
                            appState.showSettingsLockSheet = true
                        } else {
                            showCustomQRScanner = true
                        }
                    } label: {
                        Label("Eigenen vorhandenen QR-Code einlernen", systemImage: "qrcode.viewfinder")
                    }
                } header: {
                    Text("QR-Code-Hürde")
                } footer: {
                    Text("Du kannst den generierten QR-Code ausdrucken oder einfach einen bestehenden QR-Code (z. B. auf einem Buch im Regal) einlernen.")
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
            .navigationTitle("Hürden & Orte")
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

                if !appState.isSettingsLocked {
                    Button("Neuen Zufalls-QR-Code erzeugen") {
                        appState.updateQRConfig(QRUnlockConfig())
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
        .presentationDetents([.medium, .large])
    }
}
