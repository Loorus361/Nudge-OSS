import Foundation
import DeviceActivity
import ManagedSettings
import NudgeCore

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let store = NudgeStore.shared

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        if activity == NudgeConstants.learningDay {
            store.mutateRuntimeState { $0.recordLearning(minutes: 0) }
            NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true)
        } else {
            refreshWindow(activity)
        }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        refreshWindow(activity)
    }

    private func refreshWindow(_ activity: DeviceActivityName) {
        let config = store.loadConfiguration()
        if config.rules.contains(where: {
            rule in rule.periods.contains { NudgeEngine.periodActivity(rule, $0) == activity } &&
                (rule.weeklyPlan != nil || (rule.includeInSharedBudget && config.sharedBudget.isEnabled) || rule.unlockPolicy.allowLearningApp)
        }) {
            NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true)
        } else {
            NudgeEngine.recomputeAndApplyShields(store: store)
        }
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)

        let raw = event.rawValue
        let config = store.loadConfiguration()
        let now = Date()

        if activity == NudgeConstants.learningDay {
            guard raw.hasPrefix("daily_"), let minutes = Int(raw.dropFirst(6)),
                  config.rules.contains(where: \.tracksLearning) else { return }
            var earned = false
            let updated = store.mutateRuntimeState(now: now) { state in
                let before = state.hasLearningCredit(in: config)
                state.recordLearning(minutes: minutes)
                earned = !before && state.hasLearningCredit(in: config)
                if earned { state.appendEvent("Lernbonus bereit", date: now) }
            }
            if earned {
                NudgeNotifications.sendEarnReward(identifier: "nudge.learning.\(updated.dayKey)",
                    title: "Lernziel erreicht", body: "Dein Bonus wartet bis Mitternacht in Nudge auf dich.")
            }
            return
        }

        let parts = raw.split(separator: ":")
        if parts.count == 3, let total = Int(parts[1]), let minute = Int(parts[2]), minute > 0, minute <= total {
            handleMeter(String(parts[0]), activity: activity, event: event, total: total, minute: minute,
                        config: config, now: now)
            return
        }

        // Old registrations can still fire before the first launch after an update.
        if let rule = config.rules.first(where: { NudgeConstants.activityName(forRuleID: $0.id) == activity }),
           rule.weeklyPlan == nil,
           event == NudgeConstants.limitEventName(forRuleID: rule.id) || event == NudgeConstants.warnEventName(forRuleID: rule.id) {
            let total = rule.dailyLimitMinutes
            let minute = raw.hasPrefix("warn_") ? total - rule.warningBeforeMinutes : total
            handleMeter("usage", activity: activity, event: event, total: total, minute: minute, config: config, now: now)
            return
        }
        if event == NudgeConstants.sharedBudgetLimitEventName || event == NudgeConstants.sharedBudgetWarnEventName {
            let total = config.sharedBudget.dailyLimitMinutes
            let minute = event == NudgeConstants.sharedBudgetWarnEventName ? total - config.sharedBudget.warningBeforeMinutes : total
            handleMeter("shared", activity: activity, event: event, total: total, minute: minute, config: config, now: now)
            return
        }
        // End events from unlocks already in progress during an app update.
        if activity == NudgeConstants.learningBonus {
            guard raw == DailyRuntimeState.todayKey(for: now) else { return }
            store.mutateRuntimeState(now: now) { state in
                guard state.learningReset?.active == true else { return }
                if let id = state.learningReset?.ruleID { state.bonusUsage?[id] = nil }
                state.learningReset?.active = false
                state.appendEvent("Lernbonus aufgebraucht", date: now)
            }
            DeviceActivityCenter().stopMonitoring([activity])
            NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true, now: now)
            return
        }

        // 3. Individual temporary unlock usage finished
        if raw.hasPrefix("unlock_end_"),
           let id = UUID(uuidString: String(raw.dropFirst(11))) {
            let ruleName = config.rules.first(where: { $0.id == id })?.name ?? "Regel"
            store.mutateRuntimeState(now: now) { state in
                state.finishExtension(for: id, at: now)
                state.appendEvent("Verlängerung vorbei: \(ruleName)", date: now)
            }
            DeviceActivityCenter().stopMonitoring([NudgeConstants.unlockActivityName(forRuleID: id)])
            NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true, now: now)
            return
        }

        // 6. Shared budget temporary unlock finished
        if raw == NudgeConstants.sharedBudgetUnlockEndEventName.rawValue {
            store.mutateRuntimeState(now: now) { state in
                state.activeSharedBudgetUsageUnlock = false
                state.sharedBudgetUnlockUntil = nil
                state.appendEvent("Budget-Verlängerung vorbei", date: now)
            }
            DeviceActivityCenter().stopMonitoring([NudgeConstants.sharedBudgetUnlockActivityName])
            NudgeEngine.recomputeAndApplyShields(store: store, now: now)
            return
        }

        // A delayed callback from a previous unlock must not finish the new session.
        if activity.rawValue.hasPrefix("rule_learn_"), raw.hasPrefix("session_"),
           let id = UUID(uuidString: String(activity.rawValue.dropFirst("rule_learn_".count))),
           let rule = config.rules.first(where: { $0.id == id }), rule.tracksLearning, rule.permitsUnlock(at: now),
           let period = rule.period(at: now), raw.hasPrefix("session_\(period.id)_"),
           let suffix = raw.split(separator: "_").last, let minutes = Int(suffix),
           DeviceActivityCenter().events(for: activity)[event] != nil {
            let required = rule.unlockPolicy.learningRequiredMinutes
            var finished = false
            store.mutateRuntimeState(now: now) { state in
                guard NudgeEngine.status(of: rule, config: config, state: state, now: now) == .blocked(.rule(id)),
                      minutes > (state.learningProgress?[id] ?? 0) else { return }
                if state.learningProgress == nil { state.learningProgress = [:] }
                state.learningProgress?[id] = minutes
                finished = minutes >= required
            }
            guard finished else { return }
            let reward = rule.unlockPolicy.extensionMinutes
            guard NudgeEngine.grantTemporaryUnlock(
                for: .rule(rule.id),
                minutes: reward,
                reason: "Lernzeit (\(required) Min.)",
                countAsExtension: false,
                learningGoal: true,
                store: store,
                now: now
            ) else { return }

            NudgeNotifications.sendEarnReward(
                identifier: "nudge.earn.\(rule.id.uuidString)",
                title: "Stark! \(required) Min. Lernzeit geschafft",
                body: "„\(rule.name)“ ist jetzt für +\(reward) Minuten freigeschaltet."
            )
            return
        }

        // 8. Legacy global earn rule reached
        if raw.hasPrefix("earn_goal_"),
           let id = UUID(uuidString: String(raw.dropFirst(10))),
           let earnRule = config.earnRules.first(where: { $0.id == id }) {
            let stateBefore = store.mutateRuntimeState(now: now) { state in
                state.earnedCountByEarnRule[id, default: 0] += 1
                state.appendEvent("Verdient: \(earnRule.name) (+\(earnRule.rewardMinutes) Min.)", date: now)
            }

            // Unlock targeted rules (or all currently shielded rules if none specifically picked)
            let targetIDs: [UUID]
            if earnRule.targetRuleIDs.isEmpty {
                targetIDs = config.rules
                    .filter { NudgeEngine.isRuleCurrentlyShielded($0, config: config, state: stateBefore, now: now) }
                    .map(\.id)
            } else {
                targetIDs = earnRule.targetRuleIDs
            }

            for ruleID in targetIDs {
                NudgeEngine.grantTemporaryUnlock(
                    for: .rule(ruleID),
                    minutes: earnRule.rewardMinutes,
                    reason: earnRule.name,
                    countAsExtension: false,
                    store: store,
                    now: now
                )
            }

            if stateBefore.sharedBudgetLimitReached {
                NudgeEngine.grantTemporaryUnlock(
                    for: .sharedBudget,
                    minutes: earnRule.rewardMinutes,
                    reason: earnRule.name,
                    countAsExtension: false,
                    store: store,
                    now: now
                )
            }

            // Reschedule earn monitor for the next threshold step
            NudgeEngine.syncSchedulesAndShields(store: store, now: now)

            NudgeNotifications.sendEarnReward(
                title: "Stark! \(earnRule.requiredMinutes) Min. \(earnRule.name)",
                body: "Du hast dir +\(earnRule.rewardMinutes) Minuten Bonus-Zeit freigeschaltet."
            )
        }
    }
}

extension DeviceActivityMonitorExtension {
    private func handleMeter(_ prefix: String, activity: DeviceActivityName, event: DeviceActivityEvent.Name,
                             total: Int, minute: Int, config: AppConfiguration, now: Date) {
        defer { NudgeLive.refresh() }
        if prefix == "usage" {
            let zones = store.loadRuntimeState(now: now).activeZoneIDs
            guard let rule = config.rules.first(where: { rule in
                guard let period = rule.period(at: now), period.limit == total else { return false }
                return NudgeEngine.periodActivity(rule, period) == activity
            }), NudgeEngine.isRuleInScope(rule, activeZoneIDs: zones, now: now)
            else { return }
            var notice = (warn: false, limit: false)
            store.mutateRuntimeState(now: now) { state in
                notice = state.recordUsage(minute, for: rule, now: now)
                if notice.warn { state.appendEvent("Vorwarnung · \(rule.name)", date: now) }
                if notice.limit { state.appendEvent("Limit erreicht · \(rule.name)", date: now) }
            }
            if notice.limit {
                NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true, now: now)
                NudgeNotifications.sendWarning(title: "Limit erreicht · \(rule.name)", body: "Deine \(total) Minuten sind um.")
            } else if notice.warn {
                NudgeNotifications.sendWarning(title: "Noch \(total - minute) Min. übrig", body: "Gleich greift dein Limit für „\(rule.name)“.")
            }
            return
        }

        if prefix == "shared" {
            guard config.sharedBudget.isEnabled, total == config.sharedBudget.dailyLimitMinutes,
                  NudgeEngine.isSharedBudgetInScope(config, activeZoneIDs: store.loadRuntimeState(now: now).activeZoneIDs, now: now)
            else { return }
            var warn = false
            var limit = false
            store.mutateRuntimeState(now: now) { state in
                guard !state.sharedBudgetLimitReached else { return }
                if state.sharedUsage?.total != total { state.sharedUsage = UsageMeter(key: state.dayKey, total: total) }
                guard minute > (state.sharedUsage?.used ?? 0) else { return }
                state.sharedUsage?.used = minute
                if minute == total {
                    limit = true
                    state.sharedBudgetLimitReached = true
                    state.appendEvent("Gemeinsames Budget erreicht", date: now)
                } else if total - minute == config.sharedBudget.warningBeforeMinutes, state.sharedBudgetWarned != true {
                    warn = true
                    state.sharedBudgetWarned = true
                    state.appendEvent("Vorwarnung · Tagesbudget", date: now)
                }
            }
            if limit {
                NudgeEngine.recomputeAndApplyShields(store: store, now: now)
                NudgeNotifications.sendWarning(title: "Tagesbudget erreicht", body: "Deine \(total) Minuten sind aufgebraucht.")
            } else if warn {
                NudgeNotifications.sendWarning(title: "Noch \(total - minute) Min. im Tagesbudget", body: "Dein gemeinsames Budget ist fast aufgebraucht.")
            }
            return
        }

        let center = DeviceActivityCenter()
        guard center.events(for: activity)[event] != nil else { return }
        var finished = false
        store.mutateRuntimeState(now: now) { state in
            if prefix.hasPrefix("sharedExtra-"), state.activeSharedBudgetUsageUnlock {
                let previous = state.sharedUsage?.used ?? 0
                state.sharedUsage?.used = max(minute, previous)
                guard minute == total else { return }
                state.activeSharedBudgetUsageUnlock = false
                state.sharedBudgetUnlockUntil = nil
                state.appendEvent("Budget-Verlängerung vorbei", date: now)
            } else {
                let learning = prefix == "learned-" + state.dayKey
                let id = learning ? state.learningReset?.ruleID : state.activeUsageUnlockRuleIDs.first {
                    NudgeConstants.unlockActivityName(forRuleID: $0) == activity
                }
                guard let id, var meter = state.bonusUsage?[id], meter.total == total else { return }
                meter.used = max(meter.used, minute)
                state.bonusUsage?[id] = meter
                guard minute == total else { return }
                if learning {
                    state.learningReset?.active = false
                    state.bonusUsage?[id] = nil
                } else {
                    state.finishExtension(for: id, at: now)
                }
                let name = config.rules.first { $0.id == id }?.name ?? "Regel"
                state.appendEvent("Bonus vorbei · \(name)", date: now)
            }
            finished = true
        }
        if finished {
            center.stopMonitoring([activity])
            NudgeEngine.syncSchedulesAndShields(store: store, dependenciesOnly: true, now: now)
        }
    }
}
