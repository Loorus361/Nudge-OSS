import SwiftUI
import NudgeCore

struct UnlockChallengeView: View {
    @Environment(AppState.self) private var appState
    let context: ActiveChallengeContext

    @State private var typedText = ""
    @State private var nfcScanner = NFCScannerService()
    @State private var showQRScanner = false
    @State private var feedbackMessage: String?
    @State private var isErrorFeedback = false

    private var challenge: GeneratedChallenge {
        context.challenge
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if case .rule(let id) = context.target,
                       let rule = appState.config.rules.first(where: { $0.id == id }), rule.tracksLearning {
                        LearningRewardButton(rule: rule)
                    }
                    headerCard

                    switch challenge.kind {
                    case .nastyCode, .emojiCode, .emergencyCode:
                        codeChallengeSection
                    case .nfcTag:
                        nfcChallengeSection
                    case .qrCode:
                        qrChallengeSection
                    case .learningApp:
                        learningAppSection
                    }

                    if case .rule(let id) = context.target,
                       let rule = appState.config.rules.first(where: { $0.id == id }), rule.tracksLearning {
                        LearningHurdleProgress(rule: rule).paperCard()
                    }

                    if let feedbackMessage {
                        Text(feedbackMessage)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isErrorFeedback ? .red : .green)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
            .background(Color.canvas)
            .navigationTitle(context.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") {
                        appState.cancelActiveChallenge()
                    }
                }
            }
            .sheet(isPresented: $showQRScanner) {
                QRScannerSheet(
                    title: "QR-Code scannen",
                    subtitle: "Scanne deinen hinterlegten Nudge QR-Code."
                ) { scanned in
                    validateQRCode(scanned)
                }
            }
        }
    }

    private var headerCard: some View {
        VStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 36))
                .foregroundStyle(context.isEmergencySettingsUnlock ? .orange : Color.accentColor)

            Text(challenge.title)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)

            Text(challenge.subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if !context.isEmergencySettingsUnlock && !context.isTestMode {
                Text("Belohnung: +\(context.extensionMinutes) Min. Nutzungszeit")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .paperCard()
    }

    private var iconName: String {
        switch challenge.kind {
        case .nastyCode: return "keyboard.badge.ellipsis"
        case .emojiCode: return "face.smiling"
        case .nfcTag: return "sensor.tag.radiowaves.forward.fill"
        case .qrCode: return "qrcode.viewfinder"
        case .learningApp: return "sparkles"
        case .emergencyCode: return "exclamationmark.shield.fill"
        }
    }

    // MARK: - Code / Emoji / Emergency Section

    private var codeChallengeSection: some View {
        let expected = challenge.expectedCode ?? ""
        let expectedChars = Array(expected)
        let typedChars = Array(typedText)
        let matchingPrefixCount = zip(expectedChars, typedChars).prefix(while: { $0 == $1 }).count
        let hasMistake = typedChars.count > matchingPrefixCount
        let isComplete = typedText == expected && !expected.isEmpty

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Abzutippen (\(matchingPrefixCount)/\(expectedChars.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if hasMistake {
                        Text("Prüfe Zeichen \(matchingPrefixCount + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.red)
                    }
                }

                ProgressView(value: Double(matchingPrefixCount), total: Double(max(1, expectedChars.count)))
                    .tint(hasMistake ? .red : Color.accentColor)
                coloredCodeText(expectedChars: expectedChars, typedChars: typedChars)
                    .font(.system(size: challenge.kind == .emojiCode ? 23 : 20, weight: .semibold, design: .monospaced))
                    .lineSpacing(8)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
                    .textSelection(.disabled)
            }

            NoPasteTextField(text: $typedText, placeholder: "Hier abtippen…")
                .frame(maxWidth: .infinity)
                .frame(height: 46)

            if hasMistake {
                Button("Ab dem Fehler löschen") { typedText = String(typedText.prefix(matchingPrefixCount)) }
                    .font(.subheadline.bold())
            }

            Button {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                appState.completeActiveChallenge()
            } label: {
                Text(context.isTestMode ? "Test abschließen" : context.isEmergencySettingsUnlock ? context.title : "Freischalten")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(context.isEmergencySettingsUnlock ? .orange : Color.accentColor)
            .disabled(!isComplete)
        }
        .frame(maxWidth: .infinity)
    }

    private func coloredCodeText(expectedChars: [Character], typedChars: [Character]) -> Text {
        var result = Text("")
        for (index, ch) in expectedChars.enumerated() {
            let piece: Text
            if index < typedChars.count {
                if typedChars[index] == ch {
                    piece = Text(String(ch)).foregroundStyle(.green)
                } else {
                    piece = Text(String(ch)).foregroundStyle(.red).underline()
                }
            } else if index == typedChars.count {
                piece = Text(String(ch)).foregroundStyle(Color.accentColor).bold()
            } else {
                piece = Text(String(ch)).foregroundStyle(.primary)
            }
            result = result + piece
        }
        return result
    }

    // MARK: - NFC Section

    private var nfcChallengeSection: some View {
        VStack(spacing: 16) {
            if challenge.acceptedNFCTags.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    Text("Noch kein NFC-Tag angelernt")
                        .font(.headline)
                    Text("Lerne zuerst im Tab „Einrichtung“ mindestens einen NFC-Tag an, damit du diese Regel per NFC freischalten kannst.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(16)
                .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Akzeptierte Tags:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(challenge.acceptedNFCTags) { tag in
                        Label(tag.name, systemImage: "wave.3.right.circle.fill")
                            .font(.subheadline)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

                Button {
                    scanNFCToUnlock()
                } label: {
                    Label("NFC-Tag jetzt scannen", systemImage: "sensor.tag.radiowaves.forward.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private func scanNFCToUnlock() {
        Task {
            do {
                let scannedID = try await nfcScanner.scanTag(
                    prompt: "Halte deinen angelernten NFC-Tag ans iPhone."
                )
                let acceptedIDs = Set(challenge.acceptedNFCTags.map(\.tagIdentifier))
                if acceptedIDs.contains(scannedID) && appState.activeChallenge?.id == context.id {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    appState.completeActiveChallenge()
                } else {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                    isErrorFeedback = true
                    feedbackMessage = "Falscher NFC-Tag! Scanne einen der erlaubten Tags."
                }
            } catch NFCScanError.cancelled {
                // ignore
            } catch {
                isErrorFeedback = true
                feedbackMessage = error.localizedDescription
            }
        }
    }

    // MARK: - QR Section

    private var qrChallengeSection: some View {
        VStack(spacing: 16) {
            Button {
                showQRScanner = true
            } label: {
                Label("Kamera für QR-Code öffnen", systemImage: "qrcode.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func validateQRCode(_ scanned: String) {
        if let expected = challenge.expectedQRCode, scanned == expected, appState.activeChallenge?.id == context.id {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            appState.completeActiveChallenge()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            isErrorFeedback = true
            feedbackMessage = "Das ist nicht dein hinterlegter Nudge QR-Code."
        }
    }

    // MARK: - Learning App Section

    private var learningAppSection: some View {
        VStack(spacing: 12) {
            Text("Wechsle einfach in deine ausgewählte Lern-App. Sobald die Lernzeit erreicht ist, schaltet Nudge „\(context.title)“ im Hintergrund automatisch frei und schickt dir eine kurze Mitteilung.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(14)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))

            Button("Verstanden") {
                appState.cancelActiveChallenge()
            }
            .buttonStyle(.borderedProminent)
        }
    }
}
