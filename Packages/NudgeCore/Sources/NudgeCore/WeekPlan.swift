import Foundation

/// Weekdays follow Calendar (Sunday = 1). Overnight periods belong to their start day.
public struct WeekPeriod: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var weekdays: Set<Int>
    public var window: TimeWindow
    public var limit: Int
    public var strict: Bool

    public init(id: UUID = UUID(), weekdays: Set<Int> = Set(2...6),
                window: TimeWindow = TimeWindow(enabled: true, startHour: 17, endHour: 22, endMinute: 0),
                limit: Int = 30, strict: Bool = false) {
        self.id = id
        self.weekdays = weekdays
        self.window = window
        self.limit = limit
        self.strict = strict
    }

    public var dayLabel: String {
        if weekdays == Set(1...7) { return "Täglich" }
        if weekdays == Set(2...6) { return "Mo–Fr" }
        if weekdays == [1, 7] { return "Sa–So" }
        return [2,3,4,5,6,7,1].filter(weekdays.contains)
            .map { ["So","Mo","Di","Mi","Do","Fr","Sa"][$0 - 1] }.joined(separator: ", ")
    }

    private var start: Int { window.enabled ? window.startHour * 60 + window.startMinute : 0 }
    private var end: Int { window.enabled ? window.endHour * 60 + window.endMinute : 1440 }
    public var overnight: Bool { end < start }
    public var duration: Int { end - start + (overnight ? 1440 : 0) }

    public func startDay(at now: Date, calendar: Calendar = .current) -> Date? {
        guard window.isCurrentlyActive(at: now, calendar: calendar) else { return nil }
        let minutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let offset = overnight && minutes < end ? -1 : 0
        guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)),
              weekdays.contains(calendar.component(.weekday, from: day)) else { return nil }
        return day
    }

    public func endDate(at now: Date, calendar: Calendar = .current) -> Date? {
        guard let day = startDay(at: now, calendar: calendar),
              let last = calendar.date(byAdding: .day, value: overnight || !window.enabled ? 1 : 0, to: day)
        else { return nil }
        return window.enabled ? calendar.date(bySettingHour: window.endHour, minute: window.endMinute, second: 0, of: last) : last
    }

    public static func issue(in periods: [Self]) -> String? {
        guard !periods.isEmpty else { return "Füge einen Zeitraum hinzu." }
        var occupied = IndexSet()
        for period in periods {
            if period.weekdays.isEmpty { return "Wähle mindestens einen Wochentag pro Zeitraum." }
            if period.duration < 15 { return "Jeder Zeitraum muss mindestens 15 Minuten dauern." }
            if period.limit > period.duration { return "Das Limit ist länger als der Zeitraum." }
            for day in period.weekdays {
                let first = (day - 1) * 1440 + period.start
                let last = first + period.duration
                let week = 7 * 1440
                let ranges = [first..<min(last, week), 0..<max(0, last - week)]
                for range in ranges where !range.isEmpty {
                    if occupied.intersects(integersIn: range) { return "Zwei Zeiträume überschneiden sich. Prüfe auch die Nächte." }
                    occupied.insert(integersIn: range)
                }
            }
        }
        return nil
    }
}

public struct UsageMeter: Codable, Hashable, Sendable {
    public let key: String
    public let total: Int
    public var used = 0
    public var warned = false
    public var remaining: Int { max(0, total - used) }
    public init(key: String, total: Int) { self.key = key; self.total = total }
}

public struct RepeatHistory: Codable, Hashable, Sendable {
    public var level: Int
    public var ended: Date?
    public init(level: Int, ended: Date? = nil) { self.level = level; self.ended = ended }
}

public struct ExtensionOffer: Equatable, Sendable {
    public let level: Int
    public let minutes: Int
    public let waitUntil: Date?
}

extension ScreenTimeRule {
    public var periods: [WeekPeriod] {
        weeklyPlan ?? [WeekPeriod(id: id, weekdays: Set(1...7), window: timeWindow, limit: dailyLimitMinutes)]
    }

    public func period(at now: Date = Date()) -> WeekPeriod? {
        periods.first { $0.startDay(at: now) != nil }
    }

    public func periodKey(at now: Date) -> String? {
        guard let period = period(at: now), let day = period.startDay(at: now) else { return nil }
        return period.id.uuidString + "-" + DailyRuntimeState.todayKey(for: day)
    }

    public func nextStart(after now: Date, calendar: Calendar = .current) -> Date? {
        guard let weeklyPlan else { return nil }
        return weeklyPlan.flatMap { period in
            period.weekdays.compactMap { weekday -> Date? in
                let time = period.window
                let components = DateComponents(hour: time.enabled ? time.startHour : 0,
                                                minute: time.enabled ? time.startMinute : 0, weekday: weekday)
                return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
            }
        }.min()
    }

    public func permitsUnlock(at now: Date = Date()) -> Bool {
        unlockPolicy.allowUnlock && period(at: now)?.strict == false
    }

    public func offer(in state: DailyRuntimeState, now: Date = Date()) -> ExtensionOffer {
        let base = unlockPolicy.extensionMinutes
        let last = state.repeatsByRule?[id]
        let expiry = state.temporaryUnlockUntilByRule[id]
        let ended = last?.ended ?? (last != nil ? expiry.flatMap { $0 <= now ? $0 : nil } : nil)
        let gap = ended.map { max(0, now.timeIntervalSince($0)) }
        let level: Int
        if adaptiveHurdles == true {
            if let gap, gap < 1800 {
                level = min(3, (last?.level ?? 0) + (gap < 600 ? 1 : 0))
            } else {
                level = 0
            }
        } else {
            level = state.extensionsUsedByRule[id] ?? 0
        }
        let reduction = adaptiveHurdles == true ? min(2, level) * max(1, Int((Double(base) * 0.13).rounded())) : 0
        let floor = min(base, max(8, Int((Double(base) * 0.73).rounded())))
        let wait = ended?.addingTimeInterval(Double(cooldownMinutes ?? 0) * 60)
        return ExtensionOffer(level: level, minutes: max(floor, base - reduction),
                              waitUntil: wait.flatMap { $0 > now ? $0 : nil })
    }
}

extension DailyRuntimeState {
    public func meter(for rule: ScreenTimeRule, now: Date) -> UsageMeter? {
        guard let period = rule.period(at: now), let key = rule.periodKey(at: now), period.limit > 0 else { return nil }
        if let stored = usageByRule?[rule.id], stored.key == key, stored.total == period.limit { return stored }
        return UsageMeter(key: key, total: period.limit)
    }

    public mutating func recordUsage(_ minutes: Int, for rule: ScreenTimeRule, now: Date) -> (warn: Bool, limit: Bool) {
        guard var value = meter(for: rule, now: now), minutes > value.used else { return (false, false) }
        value.used = min(value.total, minutes)
        let reached = value.remaining == 0
        let warn = !reached && !value.warned && rule.warningBeforeMinutes > 0
            && value.total > rule.warningBeforeMinutes && value.remaining <= rule.warningBeforeMinutes
        value.warned = value.warned || warn
        if usageByRule == nil { usageByRule = [:] }
        usageByRule?[rule.id] = value
        if reached { limitReachedRuleIDs.insert(rule.id) }
        return (warn, reached)
    }

    public mutating func expireBonuses(in config: AppConfiguration, now: Date) {
        for (id, bonus) in bonusUsage ?? [:] {
            let rule = config.rules.first { $0.id == id }
            let expired = temporaryUnlockUntilByRule[id].map { $0 <= now } ?? false
            guard expired || rule?.periodKey(at: now) != bonus.key || rule?.permitsUnlock(at: now) != true else { continue }
            if learningReset?.ruleID == id { learningReset?.active = false }
            finishExtension(for: id, at: temporaryUnlockUntilByRule[id].map { min($0, now) } ?? now)
        }
    }

    public mutating func finishExtension(for id: UUID, at now: Date) {
        if repeatsByRule?[id]?.ended == nil { repeatsByRule?[id]?.ended = now }
        bonusUsage?[id] = nil
        activeUsageUnlockRuleIDs.remove(id)
        temporaryUnlockUntilByRule.removeValue(forKey: id)
    }
}

public struct TimeEstimate: Codable, Hashable, Sendable {
    public let remaining: Int
    public let total: Int
    public let isBonus: Bool
    public let isShared: Bool
}

extension NudgeEngine {
    public static func estimate(for rule: ScreenTimeRule, config: AppConfiguration,
                                state: DailyRuntimeState, now: Date = Date()) -> TimeEstimate? {
        guard rule.hasMeasuredTargets, state.failedSchedules?.contains(rule.id) != true else { return nil }
        let status = status(of: rule, config: config, state: state, now: now)
        guard status == .monitoring || status == .bonus else { return nil }
        let bonus = state.bonusUsage?[rule.id]
        let activeBonus = status == .bonus && bonus?.key == rule.periodKey(at: now)
            && (state.isRuleTemporarilyUnlocked(rule.id, now: now) ||
                (state.learningReset?.ruleID == rule.id && state.learningReset?.active == true))
        guard let meter = activeBonus ? bonus : state.meter(for: rule, now: now) else { return nil }
        if rule.includeInSharedBudget && isSharedBudgetInScope(config, activeZoneIDs: state.activeZoneIDs, now: now),
           !state.sharedBudgetLimitReached || state.isSharedBudgetTemporarilyUnlocked(now: now) {
            let shared = state.sharedUsage ?? UsageMeter(key: state.dayKey, total: config.sharedBudget.dailyLimitMinutes)
            guard shared.remaining < meter.remaining else {
                return TimeEstimate(remaining: meter.remaining, total: meter.total, isBonus: activeBonus, isShared: false)
            }
            return TimeEstimate(remaining: shared.remaining, total: shared.total,
                                isBonus: state.sharedBudgetLimitReached, isShared: true)
        }
        return TimeEstimate(remaining: meter.remaining, total: meter.total, isBonus: activeBonus, isShared: false)
    }
}
