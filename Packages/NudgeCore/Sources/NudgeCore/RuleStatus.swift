import Foundation
import FamilyControls

/// One source of truth for the dashboard, shield and unlock links.
public enum RuleStatus: Equatable, Sendable {
    case disabled, missingTargets, away, scheduled, monitoring, bonus
    case blocked(UnlockTarget)
}

extension NudgeEngine {
    public static func status(
        of rule: ScreenTimeRule, config: AppConfiguration,
        state: DailyRuntimeState, now: Date = Date()
    ) -> RuleStatus {
        guard rule.isEnabled else { return .disabled }
        guard rule.hasTargets else { return .missingTargets }
        if let zone = rule.zoneID, !state.activeZoneIDs.contains(zone) { return .away }
        guard let period = rule.period(at: now) else { return .scheduled }
        let sameWindow = rule.weeklyPlan == nil || state.bonusUsage?[rule.id]?.key == rule.periodKey(at: now)
        let allowsBonus = sameWindow && !period.strict && rule.unlockPolicy.allowUnlock
        let temporary = allowsBonus && state.isRuleTemporarilyUnlocked(rule.id, now: now)
        let resetActive = allowsBonus && state.learningReset?.ruleID == rule.id && state.learningReset?.active == true
            && rule.canUseLearningReset
        let exhausted = state.meter(for: rule, now: now)?.remaining == 0
            || (rule.weeklyPlan == nil && state.limitReachedRuleIDs.contains(rule.id))
        if !temporary && !resetActive && (period.limit == 0 || exhausted) {
            return .blocked(.rule(rule.id))
        }
        let budget = config.sharedBudget
        if rule.includeInSharedBudget, budget.isEnabled, budget.dailyLimitMinutes > 0,
           budget.zoneID.map(state.activeZoneIDs.contains) ?? true, state.sharedBudgetLimitReached {
            return state.isSharedBudgetTemporarilyUnlocked(now: now) ? .bonus : .blocked(.sharedBudget)
        }
        return temporary || resetActive ? .bonus : .monitoring
    }

    public static func canStartChallenge(
        for target: UnlockTarget, config: AppConfiguration,
        state: DailyRuntimeState, now: Date = Date()
    ) -> Bool {
        let policy: RuleUnlockPolicy
        let used: Int
        switch target {
        case .rule(let id):
            guard let rule = config.rules.first(where: { $0.id == id }),
                  rule.permitsUnlock(at: now), rule.offer(in: state, now: now).waitUntil == nil,
                  status(of: rule, config: config, state: state, now: now) == .blocked(target) else { return false }
            policy = rule.unlockPolicy
            used = state.extensionsUsedByRule[id] ?? 0
        case .sharedBudget:
            guard state.sharedBudgetLimitReached, !state.isSharedBudgetTemporarilyUnlocked(now: now),
                  isSharedBudgetInScope(config, activeZoneIDs: state.activeZoneIDs, now: now) else { return false }
            policy = config.sharedBudget.unlockPolicy
            used = state.totalExtensionsToday
        }
        return policy.allowUnlock && (policy.maxExtensionsPerDay.map { used < $0 } ?? true)
            && policy.hasAvailableChallenge(in: config)
    }
}

extension RuleUnlockPolicy {
    public func hasAvailableChallenge(in config: AppConfiguration) -> Bool {
        allowCode || allowEmojiCode || (allowQR && !config.qrConfig.secretCode.isEmpty)
        || (allowLearningApp && hasLearningApps)
        || (allowNFC && config.nfcTags.contains { allowedNFCTagIDs.isEmpty || allowedNFCTagIDs.contains($0.id) })
    }
}

extension ScreenTimeRule {
    public var hasMeasuredTargets: Bool {
        let selected = selection
        return !selected.applicationTokens.isEmpty || !selected.categoryTokens.isEmpty || !selected.webDomainTokens.isEmpty
    }

    public static func domain(from input: String) -> String? {
        let raw = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let url = URLComponents(string: raw.contains("://") ? raw : "https://" + raw)
        guard let url, ["http", "https"].contains(url.scheme), url.user == nil,
              var host = url.url?.host()?.lowercased(), host.utf8.count <= 253 else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, labels.allSatisfy({ label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }) else { return nil }
        return host
    }
}

public struct DaySummary: Codable, Hashable, Sendable {
    public let dayKey: String
    public let extensions: Int
    public let goals: Int
    public let learnedMinutes: Int?
    public let usedLearningReset: Bool?
    public let limits: Int

    public init(_ state: DailyRuntimeState) {
        dayKey = state.dayKey
        learnedMinutes = state.learnedMinutes
        usedLearningReset = state.learningReset != nil
        extensions = state.totalExtensionsToday
        goals = state.earnedCountByEarnRule.values.reduce(0, +)
        limits = state.limitReachedRuleIDs.count + (state.sharedBudgetLimitReached ? 1 : 0)
    }
}

public struct LearningReset: Codable, Hashable, Sendable {
    public let ruleID: UUID
    public let minutes: Int
    public var active: Bool
}

extension ScreenTimeRule {
    public var tracksLearning: Bool {
        isEnabled && hasTargets && unlockPolicy.allowUnlock && unlockPolicy.allowLearningApp && unlockPolicy.hasLearningApps
    }
    public var canUseLearningReset: Bool { tracksLearning && hasMeasuredTargets }
    public var learningReward: Int { learningReward(at: Date()) }
    public func learningReward(at now: Date) -> Int {
        let limit = period(at: now)?.limit ?? dailyLimitMinutes
        return limit > 0 ? limit : unlockPolicy.extensionMinutes
    }
}

extension AppConfiguration {
    /// Count a learning app only once even if it is linked to several rules.
    public var dailyLearningSelection: FamilyActivitySelection {
        var selection = FamilyActivitySelection()
        for rule in rules where rule.tracksLearning {
            let apps = rule.unlockPolicy.learningSelection
            selection.applicationTokens.formUnion(apps.applicationTokens)
            selection.categoryTokens.formUnion(apps.categoryTokens)
            selection.webDomainTokens.formUnion(apps.webDomainTokens)
        }
        return selection
    }
}

extension DailyRuntimeState {
    public func hasLearningCredit(in config: AppConfiguration) -> Bool {
        config.learningGoal > 0 && learningReset == nil && (learnedMinutes ?? 0) >= config.learningGoal
    }

    public func canRedeemLearningCredit(for rule: ScreenTimeRule, in config: AppConfiguration, now: Date = Date()) -> Bool {
        guard hasLearningCredit(in: config), rule.canUseLearningReset, rule.permitsUnlock(at: now),
              NudgeEngine.status(of: rule, config: config, state: self, now: now) == .blocked(.rule(rule.id)) else {
            return false
        }
        return !(rule.includeInSharedBudget && sharedBudgetLimitReached && !isSharedBudgetTemporarilyUnlocked(now: now)
                 && NudgeEngine.isSharedBudgetInScope(config, activeZoneIDs: activeZoneIDs, now: now))
    }

    @discardableResult
    public mutating func redeemLearningCredit(for rule: ScreenTimeRule, in config: AppConfiguration, now: Date) -> Bool {
        guard canRedeemLearningCredit(for: rule, in: config, now: now) else { return false }
        let reward = rule.learningReward(at: now)
        learningReset = LearningReset(ruleID: rule.id, minutes: reward, active: true)
        if bonusUsage == nil { bonusUsage = [:] }
        bonusUsage?[rule.id] = UsageMeter(key: rule.periodKey(at: now) ?? dayKey, total: reward)
        learningProgress?[rule.id] = nil
        if pendingUnlockTarget == .rule(rule.id) { pendingUnlockTarget = nil }
        appendEvent("Lernbonus für \(rule.name) · +\(reward) Min.", date: now)
        return true
    }

    public mutating func recordLearning(minutes: Int) {
        learnedMinutes = max(learnedMinutes ?? 0, minutes)
    }
}
