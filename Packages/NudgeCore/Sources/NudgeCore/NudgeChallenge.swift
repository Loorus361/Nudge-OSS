import Foundation

public enum ChallengeKind: String, Codable, Hashable, Sendable {
    case nastyCode
    case emojiCode
    case nfcTag
    case qrCode
    case learningApp
    case emergencyCode
}

public struct GeneratedChallenge: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let kind: ChallengeKind
    public let title: String
    public let subtitle: String
    /// Required text for code/emoji/emergency challenges
    public let expectedCode: String?
    /// Accepted NFC tag identifiers (if kind == .nfcTag)
    public let acceptedNFCTags: [RegisteredNFCTag]
    /// Accepted QR payload (if kind == .qrCode)
    public let expectedQRCode: String?
    /// Step number (1, 2, 3...)
    public let escalationStep: Int

    public init(
        id: UUID = UUID(),
        kind: ChallengeKind,
        title: String,
        subtitle: String,
        expectedCode: String? = nil,
        acceptedNFCTags: [RegisteredNFCTag] = [],
        expectedQRCode: String? = nil,
        escalationStep: Int
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.expectedCode = expectedCode
        self.acceptedNFCTags = acceptedNFCTags
        self.expectedQRCode = expectedQRCode
        self.escalationStep = escalationStep
    }
}

public enum NudgeChallengeGenerator {
    /// Intentionally annoying-to-type symbols that ALL exist on the standard German iOS keyboard
    /// (`#+=` page or verified long-presses: &->§, %->‰, ?->¿, !->¡, =->≠, 0->°).
    /// Removed `±`, `÷`, `×`, `µ` since they are NOT available on the German iOS keyboard.
    private static let nastySymbols: [Character] = Array("§‰¿¡≠~\\^€$£¥[]{}|•#%*+=<>@&°")
    private static let trickyLetters: [Character] = Array("QWXZYqwxzy0123456789")

    /// Obscure, hard-to-find emojis that force scrolling / searching instead of autopilot tapping.
    private static let obscureEmojis: [String] = [
        "🦔", "🪕", "🪫", "🪜", "🧄", "🫧", "🧲", "🪁", "🫚", "🦪",
        "🧭", "🧵", "🪡", "🪘", "🪗", "🪃", "🛷", "🪤", "🪠", "🪣",
        "🪥", "🪦", "🪧", "🪨", "🪵", "🪶", "🪲", "🪳", "🪰", "🪱",
        "🦩", "🦚", "🦜", "🦢", "🦦", "🦥", "🦨", "🦡", "🦫", "🦭",
        "🫖", "🫕", "🫔", "🫓", "🫑", "🫒", "🫐", "🫘", "🫙", "🥨"
    ]

    /// Generates an escalating challenge matching the user's preferences:
    /// - Extension #1: 12 nasty characters (no copy-paste)
    /// - Extension #2: 14-16 mix of nasty characters + obscure emojis (if allowed)
    /// - Extension #3+: Randomly rotates between NFC tag, QR code, and increasingly long nasty/emoji codes
    ///   (respecting what is enabled and actually set up for the rule/zone).
    public static func generate(
        policy: RuleUnlockPolicy,
        extensionCountToday: Int,
        availableTags: [RegisteredNFCTag],
        qrConfig: QRUnlockConfig,
        forcedKind: ChallengeKind? = nil
    ) -> GeneratedChallenge {
        let step = extensionCountToday + 1

        let eligibleTags: [RegisteredNFCTag]
        if policy.allowedNFCTagIDs.isEmpty {
            eligibleTags = availableTags
        } else {
            let allowedSet = Set(policy.allowedNFCTagIDs)
            eligibleTags = availableTags.filter { allowedSet.contains($0.id) }
        }

        let canNFC = policy.allowNFC && !eligibleTags.isEmpty
        let canQR = policy.allowQR && !qrConfig.secretCode.isEmpty
        let canEmoji = policy.allowEmojiCode
        let canCode = policy.allowCode
        let canLearning = policy.allowLearningApp && policy.hasLearningApps

        let chosenKind: ChallengeKind
        if let forcedKind {
            chosenKind = forcedKind
        } else if !canCode && !canEmoji && !canQR && policy.allowNFC && eligibleTags.isEmpty {
            // User explicitly selected ONLY NFC, so show NFC card (with clear setup hint) instead of falling back to code!
            chosenKind = .nfcTag
        } else if !canCode && !canEmoji && !canNFC && !canQR && canLearning {
            chosenKind = .learningApp
        } else if step == 1 {
            if canCode {
                chosenKind = .nastyCode
            } else if canEmoji {
                chosenKind = .emojiCode
            } else if canNFC {
                chosenKind = .nfcTag
            } else if canQR {
                chosenKind = .qrCode
            } else if canLearning {
                chosenKind = .learningApp
            } else {
                chosenKind = .nastyCode
            }
        } else if step == 2 {
            if canEmoji {
                chosenKind = .emojiCode
            } else if canCode {
                chosenKind = .nastyCode
            } else if canNFC {
                chosenKind = .nfcTag
            } else if canQR {
                chosenKind = .qrCode
            } else if canLearning {
                chosenKind = .learningApp
            } else {
                chosenKind = .nastyCode
            }
        } else {
            // Step 3+: prefer physical friction (NFC / QR) mixed randomly with escalating long codes
            var pool: [ChallengeKind] = []
            if canNFC {
                pool.append(.nfcTag)
                pool.append(.nfcTag)
            }
            if canQR {
                pool.append(.qrCode)
                pool.append(.qrCode)
            }
            if canEmoji { pool.append(.emojiCode) }
            if canCode { pool.append(.nastyCode) }
            chosenKind = pool.randomElement() ?? (canLearning ? .learningApp : .nastyCode)
        }

        switch chosenKind {
        case .nastyCode:
            let length = step == 1 ? 12 : (step == 2 ? 18 : min(60, 14 + step * 8))
            let code = randomNastyCode(length: length)
            return GeneratedChallenge(
                kind: .nastyCode,
                title: "Verlängerung #\(step) · Fieser Code",
                subtitle: "Tippe alle \(length) Zeichen exakt ab (Einfügen ist blockiert).",
                expectedCode: code,
                escalationStep: step
            )

        case .emojiCode:
            let emojiCount = step <= 2 ? 5 : min(12, 3 + step * 2)
            let symbolCount = step <= 2 ? 8 : min(24, 6 + step * 3)
            let code = randomEmojiMixCode(emojiCount: emojiCount, symbolCount: symbolCount)
            return GeneratedChallenge(
                kind: .emojiCode,
                title: "Verlängerung #\(step) · Emoji-Suche",
                subtitle: "Suche die Emojis und Sonderzeichen zusammen – kein Copy & Paste.",
                expectedCode: code,
                escalationStep: step
            )

        case .nfcTag:
            let tagNames = eligibleTags.map(\.name).joined(separator: ", ")
            return GeneratedChallenge(
                kind: .nfcTag,
                title: "Verlängerung #\(step) · NFC-Tag scannen",
                subtitle: eligibleTags.isEmpty
                    ? "Halte einen angelernten NFC-Tag an die Oberkante deines iPhones."
                    : "Steh kurz auf und scanne: \(tagNames)",
                acceptedNFCTags: eligibleTags,
                escalationStep: step
            )

        case .qrCode:
            return GeneratedChallenge(
                kind: .qrCode,
                title: "Verlängerung #\(step) · QR-Code scannen",
                subtitle: "Scanne deinen hinterlegten QR-Code (\(qrConfig.label)) mit der Kamera.",
                expectedQRCode: qrConfig.secretCode,
                escalationStep: step
            )

        case .learningApp:
            return GeneratedChallenge(
                kind: .learningApp,
                title: "Lernzeit-Hürde",
                subtitle: "Nutze deine gewählte Lern-App für \(policy.learningRequiredMinutes) Minuten – danach schaltet sich diese Regel automatisch für +\(policy.extensionMinutes) Min. frei.",
                escalationStep: step
            )

        case .emergencyCode:
            return generateEmergencySettingsChallenge(length: 55)
        }
    }

    public static func generateEmergencySettingsChallenge(length: Int = 55) -> GeneratedChallenge {
        let safeLength = max(30, min(100, length))
        let code = randomNastyCode(length: safeLength)
        return GeneratedChallenge(
            kind: .emergencyCode,
            title: "Notfall-Entsperrung",
            subtitle: "Warnung: Du bist dabei, deine eigene Schutzsperre vorzeitig aufzuheben. Tippe alle \(safeLength) Zeichen exakt ab, wenn es wirklich nötig ist.",
            expectedCode: code,
            escalationStep: 99
        )
    }

    public static func randomNastyCode(length: Int) -> String {
        var result = ""
        result.reserveCapacity(length)
        for index in 0..<length {
            // ~70% annoying symbols, ~30% tricky alphanumeric so you constantly switch keyboard layouts
            if index % 3 != 2 {
                if let ch = nastySymbols.randomElement() {
                    result.append(ch)
                }
            } else {
                if let ch = trickyLetters.randomElement() {
                    result.append(ch)
                }
            }
        }
        return result
    }

    public static func randomEmojiMixCode(emojiCount: Int, symbolCount: Int) -> String {
        var tokens: [String] = []
        let pickedEmojis = Array(obscureEmojis.shuffled().prefix(emojiCount))
        tokens.append(contentsOf: pickedEmojis)
        for _ in 0..<symbolCount {
            if let ch = nastySymbols.randomElement() {
                tokens.append(String(ch))
            }
        }
        return tokens.shuffled().joined()
    }
}
