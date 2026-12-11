import Foundation
import FamilyControls
import ManagedSettings

// MARK: - Location Zone

public struct LocationZone: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var latitude: Double
    public var longitude: Double
    public var radiusMeters: Double
    public var symbol: String

    public init(
        id: UUID = UUID(),
        name: String,
        latitude: Double,
        longitude: Double,
        radiusMeters: Double = 150,
        symbol: String = "house.fill"
    ) {
        self.id = id
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
        self.radiusMeters = max(100, min(1000, radiusMeters))
        self.symbol = symbol
    }
}

// MARK: - Time Window

public struct TimeWindow: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var startHour: Int
    public var startMinute: Int
    public var endHour: Int
    public var endMinute: Int

    public init(
        enabled: Bool = false,
        startHour: Int = 18,
        startMinute: Int = 0,
        endHour: Int = 23,
        endMinute: Int = 30
    ) {
        self.enabled = enabled
        self.startHour = startHour
        self.startMinute = startMinute
        self.endHour = endHour
        self.endMinute = endMinute
    }

    public var startDateComponents: DateComponents {
        DateComponents(hour: startHour, minute: startMinute)
    }

    public var endDateComponents: DateComponents {
        DateComponents(hour: endHour, minute: endMinute)
    }

    public var formattedRange: String {
        guard enabled else { return "Ganztägig" }
        return String(format: "%02d:%02d – %02d:%02d", startHour, startMinute, endHour, endMinute)
    }

    public func isCurrentlyActive(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard enabled else { return true }
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let startTotal = startHour * 60 + startMinute
        let endTotal = endHour * 60 + endMinute

        if startTotal == endTotal {
            return true
        } else if startTotal < endTotal {
            return nowMinutes >= startTotal && nowMinutes < endTotal
        } else {
            // Overnight window (e.g. 21:00 – 07:00)
            return nowMinutes >= startTotal || nowMinutes < endTotal
        }
    }
}

// MARK: - Unlock Policy

public struct RuleUnlockPolicy: Codable, Hashable, Sendable {
    public var allowUnlock: Bool
    public var extensionMinutes: Int
    public var allowCode: Bool
    public var allowEmojiCode: Bool
    public var allowNFC: Bool
    public var allowQR: Bool
    public var allowLearningApp: Bool
    public var learningSelectionData: Data
    public var learningRequiredMinutes: Int
    /// Empty means any registered NFC tag is accepted; otherwise only matching tag IDs.
    public var allowedNFCTagIDs: [UUID]
    public var maxExtensionsPerDay: Int?

    public init(
        allowUnlock: Bool = true,
        extensionMinutes: Int = 10,
        allowCode: Bool = true,
        allowEmojiCode: Bool = true,
        allowNFC: Bool = true,
        allowQR: Bool = true,
        allowLearningApp: Bool = false,
        learningSelection: FamilyActivitySelection = FamilyActivitySelection(),
        learningRequiredMinutes: Int = 10,
        allowedNFCTagIDs: [UUID] = [],
        maxExtensionsPerDay: Int? = nil
    ) {
        self.allowUnlock = allowUnlock
        self.extensionMinutes = extensionMinutes
        self.allowCode = allowCode
        self.allowEmojiCode = allowEmojiCode
        self.allowNFC = allowNFC
        self.allowQR = allowQR
        self.allowLearningApp = allowLearningApp
        self.learningSelectionData = ScreenTimeRule.encodeSelection(learningSelection)
        self.learningRequiredMinutes = learningRequiredMinutes
        self.allowedNFCTagIDs = allowedNFCTagIDs
        self.maxExtensionsPerDay = maxExtensionsPerDay
    }

    public var learningSelection: FamilyActivitySelection {
        get { ScreenTimeRule.decodeSelection(learningSelectionData) }
        set { learningSelectionData = ScreenTimeRule.encodeSelection(newValue) }
    }

    public var hasLearningApps: Bool {
        let sel = learningSelection
        return !sel.applicationTokens.isEmpty || !sel.categoryTokens.isEmpty || !sel.webDomainTokens.isEmpty
    }

    enum CodingKeys: String, CodingKey {
        case allowUnlock, extensionMinutes, allowCode, allowEmojiCode, allowNFC, allowQR
        case allowLearningApp, learningSelectionData, learningRequiredMinutes
        case allowedNFCTagIDs, maxExtensionsPerDay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowUnlock = try c.decodeIfPresent(Bool.self, forKey: .allowUnlock) ?? true
        extensionMinutes = try c.decodeIfPresent(Int.self, forKey: .extensionMinutes) ?? 10
        allowCode = try c.decodeIfPresent(Bool.self, forKey: .allowCode) ?? true
        allowEmojiCode = try c.decodeIfPresent(Bool.self, forKey: .allowEmojiCode) ?? true
        allowNFC = try c.decodeIfPresent(Bool.self, forKey: .allowNFC) ?? true
        allowQR = try c.decodeIfPresent(Bool.self, forKey: .allowQR) ?? true
        allowLearningApp = try c.decodeIfPresent(Bool.self, forKey: .allowLearningApp) ?? false
        learningSelectionData = try c.decodeIfPresent(Data.self, forKey: .learningSelectionData) ?? Data()
        learningRequiredMinutes = try c.decodeIfPresent(Int.self, forKey: .learningRequiredMinutes) ?? 10
        allowedNFCTagIDs = try c.decodeIfPresent([UUID].self, forKey: .allowedNFCTagIDs) ?? []
        maxExtensionsPerDay = try c.decodeIfPresent(Int.self, forKey: .maxExtensionsPerDay)
    }
}

// MARK: - Screen Time Rule

public struct ScreenTimeRule: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var selectionData: Data
    public var customDomains: [String]
    /// nil = everywhere (not restricted to a specific zone)
    public var zoneID: UUID?
    public var timeWindow: TimeWindow
    public var weeklyPlan: [WeekPeriod]?
    public var adaptiveHurdles: Bool?
    public var cooldownMinutes: Int?
    /// 0 = instant block while active; > 0 = daily usage allowance in minutes
    public var dailyLimitMinutes: Int
    /// Minutes before limit to fire a gentle push warning (0 = disabled)
    public var warningBeforeMinutes: Int
    public var includeInSharedBudget: Bool
    public var unlockPolicy: RuleUnlockPolicy

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        selection: FamilyActivitySelection = FamilyActivitySelection(),
        customDomains: [String] = [],
        zoneID: UUID? = nil,
        timeWindow: TimeWindow = TimeWindow(),
        dailyLimitMinutes: Int = 30,
        warningBeforeMinutes: Int = 5,
        includeInSharedBudget: Bool = true,
        unlockPolicy: RuleUnlockPolicy = RuleUnlockPolicy()
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.selectionData = Self.encodeSelection(selection)
        self.customDomains = customDomains
        self.zoneID = zoneID
        self.timeWindow = timeWindow
        self.dailyLimitMinutes = dailyLimitMinutes
        self.warningBeforeMinutes = warningBeforeMinutes
        self.includeInSharedBudget = includeInSharedBudget
        self.unlockPolicy = unlockPolicy
    }

    public var selection: FamilyActivitySelection {
        get { Self.decodeSelection(selectionData) }
        set { selectionData = Self.encodeSelection(newValue) }
    }

    public var hasTargets: Bool {
        let sel = selection
        return !sel.applicationTokens.isEmpty
            || !sel.categoryTokens.isEmpty
            || !sel.webDomainTokens.isEmpty
            || !normalizedCustomDomains.isEmpty
    }

    public var targetSummary: String {
        let sel = selection
        var parts: [String] = []
        if !sel.applicationTokens.isEmpty {
            parts.append("\(sel.applicationTokens.count) \(sel.applicationTokens.count == 1 ? "App" : "Apps")")
        }
        if !sel.categoryTokens.isEmpty {
            parts.append("\(sel.categoryTokens.count) \(sel.categoryTokens.count == 1 ? "Kategorie" : "Kategorien")")
        }
        let domainCount = sel.webDomainTokens.count + normalizedCustomDomains.count
        if domainCount > 0 {
            parts.append("\(domainCount) \(domainCount == 1 ? "Website" : "Websites")")
        }
        return parts.isEmpty ? "Noch nichts gewählt" : parts.joined(separator: " · ")
    }

    public var normalizedCustomDomains: [String] {
        var seen = Set<String>()
        return customDomains.compactMap(Self.domain(from:)).filter { seen.insert($0).inserted }
    }

    public static func encodeSelection(_ selection: FamilyActivitySelection) -> Data {
        (try? JSONEncoder().encode(selection)) ?? Data()
    }

    public static func decodeSelection(_ data: Data) -> FamilyActivitySelection {
        (try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)) ?? FamilyActivitySelection()
    }
}

// MARK: - Shared Daily Budget

public struct SharedBudgetConfig: Codable, Hashable, Sendable {
    public var isEnabled: Bool
    public var dailyLimitMinutes: Int
    public var warningBeforeMinutes: Int
    /// Optional zone filter; nil means everywhere
    public var zoneID: UUID?
    public var unlockPolicy: RuleUnlockPolicy

    public init(
        isEnabled: Bool = false,
        dailyLimitMinutes: Int = 45,
        warningBeforeMinutes: Int = 5,
        zoneID: UUID? = nil,
        unlockPolicy: RuleUnlockPolicy = RuleUnlockPolicy(extensionMinutes: 10)
    ) {
        self.isEnabled = isEnabled
        self.dailyLimitMinutes = dailyLimitMinutes
        self.warningBeforeMinutes = warningBeforeMinutes
        self.zoneID = zoneID
        self.unlockPolicy = unlockPolicy
    }
}

// MARK: - Earn Rule (Positive Nudging, e.g. Korean Learning App -> Unlock YouTube)

public struct EarnRule: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var learningSelectionData: Data
    public var requiredMinutes: Int
    public var rewardMinutes: Int
    /// Empty means unlocks all currently shielded rules; otherwise only specified rules
    public var targetRuleIDs: [UUID]

    public init(
        id: UUID = UUID(),
        name: String = "Koreanisch lernen",
        isEnabled: Bool = true,
        learningSelection: FamilyActivitySelection = FamilyActivitySelection(),
        requiredMinutes: Int = 10,
        rewardMinutes: Int = 15,
        targetRuleIDs: [UUID] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.learningSelectionData = ScreenTimeRule.encodeSelection(learningSelection)
        self.requiredMinutes = requiredMinutes
        self.rewardMinutes = rewardMinutes
        self.targetRuleIDs = targetRuleIDs
    }

    public var learningSelection: FamilyActivitySelection {
        get { ScreenTimeRule.decodeSelection(learningSelectionData) }
        set { learningSelectionData = ScreenTimeRule.encodeSelection(newValue) }
    }

    public var hasLearningApps: Bool {
        let sel = learningSelection
        return !sel.applicationTokens.isEmpty || !sel.categoryTokens.isEmpty || !sel.webDomainTokens.isEmpty
    }
}

// MARK: - NFC & QR Configuration

public struct RegisteredNFCTag: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var tagIdentifier: String
    public var zoneID: UUID?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        tagIdentifier: String,
        zoneID: UUID? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.tagIdentifier = tagIdentifier
        self.zoneID = zoneID
        self.createdAt = createdAt
    }
}

public struct QRUnlockConfig: Codable, Hashable, Sendable {
    public var secretCode: String
    public var label: String

    public init(
        secretCode: String = "NUDGE-QR-\(UUID().uuidString.prefix(12).uppercased())",
        label: String = "Mein Nudge QR-Code"
    ) {
        self.secretCode = secretCode
        self.label = label
    }
}

// MARK: - Settings Lock-In (Self-Protection)

public struct SettingsLockState: Codable, Hashable, Sendable {
    public var lockedUntil: Date?
    public var emergencyCodeLength: Int
    /// Kept separate from rules so duplicating one never copies its protection.
    fileprivate var ruleLocks: [UUID: RuleLock]?

    fileprivate struct RuleLock: Codable, Hashable, Sendable {
        let until: Date
        let tagIDs: Set<UUID>
    }

    public init(lockedUntil: Date? = nil, emergencyCodeLength: Int = 55) {
        self.lockedUntil = lockedUntil
        self.emergencyCodeLength = emergencyCodeLength
    }

    public func isLocked(at date: Date = Date()) -> Bool {
        guard let lockedUntil else { return false }
        return lockedUntil > date
    }

    public func remainingDescription(at date: Date = Date()) -> String {
        guard let lockedUntil, lockedUntil > date else { return "Entsperrt" }
        let seconds = Int(lockedUntil.timeIntervalSince(date))
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        if days > 0 {
            return "\(days) T \(hours) Std."
        } else if hours > 0 {
            return "\(hours) Std. \(minutes) Min."
        } else {
            return "\(max(1, minutes)) Min."
        }
    }
}

// MARK: - Complete Persistent App Configuration

public struct AppConfiguration: Codable, Hashable, Sendable {
    public var zones: [LocationZone]
    public var rules: [ScreenTimeRule]
    public var sharedBudget: SharedBudgetConfig
    public var earnRules: [EarnRule]
    public var nfcTags: [RegisteredNFCTag]
    public var qrConfig: QRUnlockConfig
    public var settingsLock: SettingsLockState
    /// nil keeps the default for older installations. Zero turns off the daily reward.
    public var learningResetMinutes: Int?
    public var learningGoal: Int { learningResetMinutes ?? 15 }

    public init(
        zones: [LocationZone] = [],
        rules: [ScreenTimeRule] = [],
        sharedBudget: SharedBudgetConfig = SharedBudgetConfig(),
        earnRules: [EarnRule] = [],
        nfcTags: [RegisteredNFCTag] = [],
        qrConfig: QRUnlockConfig = QRUnlockConfig(),
        settingsLock: SettingsLockState = SettingsLockState()
    ) {
        self.zones = zones
        self.rules = rules
        self.sharedBudget = sharedBudget
        self.earnRules = earnRules
        self.nfcTags = nfcTags
        self.qrConfig = qrConfig
        self.settingsLock = settingsLock
    }
}

// MARK: - Protection against editing (independent of usage limits)

public enum ProtectionScope: Hashable, Identifiable, Sendable {
    case all
    case rule(UUID)

    public var id: Self { self }
}

extension SettingsLockState {
    public func deadline(for scope: ProtectionScope, at now: Date = Date()) -> Date? {
        let until: Date?
        switch scope {
        case .all: until = lockedUntil
        case .rule(let id): until = ruleLocks?[id]?.until
        }
        guard let until, until > now else { return nil }
        return until
    }
}

extension AppConfiguration {
    public mutating func setProtection(_ scope: ProtectionScope, until date: Date?) {
        switch scope {
        case .all:
            settingsLock.lockedUntil = date
        case .rule(let id):
            var locks = settingsLock.ruleLocks ?? [:]
            if let date, let rule = rules.first(where: { $0.id == id }) {
                let allowed = rule.unlockPolicy.allowedNFCTagIDs
                let tags = nfcTags.filter { allowed.isEmpty || allowed.contains($0.id) }
                locks[id] = .init(until: date, tagIDs: Set(tags.map(\.id)))
            } else {
                locks[id] = nil
            }
            settingsLock.ruleLocks = locks.isEmpty ? nil : locks
        }
    }

    /// A tag added for an experiment cannot unlock an already protected rule.
    public func tags(for rule: ScreenTimeRule, at now: Date = Date()) -> [RegisteredNFCTag] {
        guard let lock = settingsLock.ruleLocks?[rule.id], lock.until > now else { return nfcTags }
        return nfcTags.filter { lock.tagIDs.contains($0.id) }
    }

    public func protection(for id: UUID, at now: Date = Date()) -> ProtectionScope? {
        if settingsLock.isLocked(at: now) { return .all }
        return settingsLock.deadline(for: .rule(id), at: now) == nil ? nil : .rule(id)
    }

    public func protectedRules(at now: Date = Date()) -> [ScreenTimeRule] {
        rules.filter { settingsLock.deadline(for: .rule($0.id), at: now) != nil }
    }

    /// Check the original configuration so deletion and indirect edits are covered too.
    public func blockingProtection(for proposed: AppConfiguration, at now: Date = Date()) -> ProtectionScope? {
        if settingsLock.isLocked(at: now) || settingsLock != proposed.settingsLock { return .all }
        for rule in protectedRules(at: now) {
            let scope = ProtectionScope.rule(rule.id)
            guard proposed.rules.first(where: { $0.id == rule.id }) == rule else { return scope }
            if let zone = rule.zoneID,
               zones.first(where: { $0.id == zone }) != proposed.zones.first(where: { $0.id == zone }) {
                return scope
            }
            let policy = rule.unlockPolicy
            guard policy.allowUnlock else { continue }
            if policy.allowQR && qrConfig != proposed.qrConfig { return scope }
            if policy.allowNFC && nfcTags != proposed.nfcTags {
                if tags(for: rule, at: now) != proposed.tags(for: rule, at: now) { return scope }
            }
        }
        return nil
    }
}

// MARK: - Unlock Target

public enum UnlockTarget: Codable, Hashable, Sendable {
    case rule(UUID)
    case sharedBudget

    public var queryValue: String {
        switch self {
        case .rule(let id): return "rule:\(id.uuidString)"
        case .sharedBudget: return "shared"
        }
    }

    public static func from(queryValue: String) -> UnlockTarget? {
        if queryValue == "shared" { return .sharedBudget }
        if queryValue.hasPrefix("rule:"),
           let id = UUID(uuidString: String(queryValue.dropFirst(5))) {
            return .rule(id)
        }
        return nil
    }
}

// MARK: - Daily Runtime State (Reset automatically every calendar day)

public struct DailyRuntimeState: Codable, Hashable, Sendable {
    public var dayKey: String
    /// IDs of LocationZones the user is currently physically inside
    public var activeZoneIDs: Set<UUID>
    /// Rule IDs whose daily usage limit was reached today
    public var limitReachedRuleIDs: Set<UUID>
    /// Whether the shared budget limit was reached today
    public var sharedBudgetLimitReached: Bool
    /// How many times each rule was extended today (drives escalation)
    public var extensionsUsedByRule: [UUID: Int]
    /// Total extensions across all rules today
    public var totalExtensionsToday: Int
    /// Temporary unlock expiration timestamps (fallback + UI display)
    public var temporaryUnlockUntilByRule: [UUID: Date]
    public var sharedBudgetUnlockUntil: Date?
    /// Active bonus unlock sessions currently being monitored by DeviceActivityEvent
    public var activeUsageUnlockRuleIDs: Set<UUID>
    public var activeSharedBudgetUsageUnlock: Bool
    /// How many times each earn rule has triggered today
    public var earnedCountByEarnRule: [UUID: Int]
    /// Pending unlock target set by ShieldActionExtension when user taps the shield button
    public var pendingUnlockTarget: UnlockTarget?
    /// Last few status messages for transparency
    public var recentEvents: [String]
    /// Aggregates only. Existing installations have no history yet.
    public var previousDays: [DaySummary]?
    public var learnedMinutes: Int?
    public var learningProgress: [UUID: Int]?
    public var learningReset: LearningReset?
    public var learningTrackingFailed: Bool?
    public var warnedRuleIDs: Set<UUID>?
    public var sharedBudgetWarned: Bool?
    public var usageByRule: [UUID: UsageMeter]?
    public var bonusUsage: [UUID: UsageMeter]?
    public var sharedUsage: UsageMeter?
    public var repeatsByRule: [UUID: RepeatHistory]?
    public var failedSchedules: Set<UUID>?

    public init(
        dayKey: String = DailyRuntimeState.todayKey(),
        activeZoneIDs: Set<UUID> = [],
        limitReachedRuleIDs: Set<UUID> = [],
        sharedBudgetLimitReached: Bool = false,
        extensionsUsedByRule: [UUID: Int] = [:],
        totalExtensionsToday: Int = 0,
        temporaryUnlockUntilByRule: [UUID: Date] = [:],
        sharedBudgetUnlockUntil: Date? = nil,
        activeUsageUnlockRuleIDs: Set<UUID> = [],
        activeSharedBudgetUsageUnlock: Bool = false,
        earnedCountByEarnRule: [UUID: Int] = [:],
        pendingUnlockTarget: UnlockTarget? = nil,
        recentEvents: [String] = []
    ) {
        self.dayKey = dayKey
        self.activeZoneIDs = activeZoneIDs
        self.limitReachedRuleIDs = limitReachedRuleIDs
        self.sharedBudgetLimitReached = sharedBudgetLimitReached
        self.extensionsUsedByRule = extensionsUsedByRule
        self.totalExtensionsToday = totalExtensionsToday
        self.temporaryUnlockUntilByRule = temporaryUnlockUntilByRule
        self.sharedBudgetUnlockUntil = sharedBudgetUnlockUntil
        self.activeUsageUnlockRuleIDs = activeUsageUnlockRuleIDs
        self.activeSharedBudgetUsageUnlock = activeSharedBudgetUsageUnlock
        self.earnedCountByEarnRule = earnedCountByEarnRule
        self.pendingUnlockTarget = pendingUnlockTarget
        self.recentEvents = recentEvents
    }

    public static func todayKey(for date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public mutating func appendEvent(_ message: String, date: Date = Date()) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let line = "\(formatter.string(from: date)) · \(message)"
        recentEvents.insert(line, at: 0)
        if recentEvents.count > 20 {
            recentEvents = Array(recentEvents.prefix(20))
        }
    }

    public mutating func rolloverIfNeeded(now: Date = Date()) -> Bool {
        let currentKey = Self.todayKey(for: now)
        guard dayKey != currentKey else { return false }
        let keptZones = activeZoneIDs
        let cutoff = Self.todayKey(for: Calendar.current.date(byAdding: .day, value: -6, to: now) ?? now)
        let history = ((previousDays ?? []) + [DaySummary(self)]).filter {
            $0.dayKey >= cutoff && $0.dayKey < currentKey
        }
        // Preserve the tail of an overnight interval. Its dated key prevents reuse next evening.
        let yesterday = Self.todayKey(for: Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now)
        let overnight = usageByRule?.filter { $0.value.key.hasSuffix(yesterday) }
        let failures = failedSchedules
        self = DailyRuntimeState(dayKey: currentKey, activeZoneIDs: keptZones)
        usageByRule = overnight
        failedSchedules = failures
        previousDays = history
        appendEvent("Neuer Tag – Limits zurückgesetzt", date: now)
        return true
    }

    public func isRuleTemporarilyUnlocked(_ ruleID: UUID, now: Date = Date()) -> Bool {
        if activeUsageUnlockRuleIDs.contains(ruleID) {
            if let until = temporaryUnlockUntilByRule[ruleID], until <= now {
                return false
            }
            return true
        }
        if let until = temporaryUnlockUntilByRule[ruleID], until > now {
            return true
        }
        return false
    }

    public func isSharedBudgetTemporarilyUnlocked(now: Date = Date()) -> Bool {
        if activeSharedBudgetUsageUnlock {
            if let until = sharedBudgetUnlockUntil, until <= now {
                return false
            }
            return true
        }
        if let until = sharedBudgetUnlockUntil, until > now {
            return true
        }
        return false
    }
}
