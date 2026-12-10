import Foundation
import DeviceActivity
import ManagedSettings
import NudgeCore

final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    private let store = NudgeStore.shared

    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        // Triggers automatic daily rollover at midnight and applies time-window shields
        _ = store.loadRuntimeState()
        NudgeEngine.recomputeAndApplyShields(store: store)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        NudgeEngine.recomputeAndApplyShields(store: store)
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)

        let raw = event.rawValue
        let config = store.loadConfiguration()
        let now = Date()

        // 1. Individual rule warning
        if raw.hasPrefix("warn_"),
           let id = UUID(uuidString: String(raw.dropFirst(5))),
           let rule = config.rules.first(where: { $0.id == id }) {
            NudgeNotifications.sendWarning(
                title: "Noch \(rule.warningBeforeMinutes) Min. übrig",
                body: "Gleich greift dein Limit für „\(rule.name)“. Zeit, langsam abzuschließen."
            )
            store.mutateRuntimeState(now: now) { state in
                state.appendEvent("Vorwarnung: \(rule.name) (\(rule.warningBeforeMinutes) Min.)", date: now)
            }
            return
        }

        // 2. Individual rule daily limit reached
        if raw.hasPrefix("limit_"),
           let id = UUID(uuidString: String(raw.dropFirst(6))),
           let rule = config.rules.first(where: { $0.id == id }) {
            store.mutateRuntimeState(now: now) { state in
                state.limitReachedRuleIDs.insert(id)
                state.appendEvent("Limit erreicht: \(rule.name)", date: now)
            }
            // Apply shield AND start fresh learning-app monitor now that the rule is shielded
            NudgeEngine.syncSchedulesAndShields(store: store, resetLearningMonitors: true, now: now)
            NudgeNotifications.sendWarning(
                title: "Limit erreicht · \(rule.name)",
                body: "Deine \(rule.dailyLimitMinutes) Minuten sind um."
            )
            return
        }

        // 3. Individual temporary unlock usage finished
        if raw.hasPrefix("unlock_end_"),
           let id = UUID(uuidString: String(raw.dropFirst(11))) {
            let ruleName = config.rules.first(where: { $0.id == id })?.name ?? "Regel"
            store.mutateRuntimeState(now: now) { state in
                state.activeUsageUnlockRuleIDs.remove(id)
                state.temporaryUnlockUntilByRule.removeValue(forKey: id)
                state.appendEvent("Verlängerung vorbei: \(ruleName)", date: now)
            }
            DeviceActivityCenter().stopMonitoring([NudgeConstants.unlockActivityName(forRuleID: id)])
            NudgeEngine.syncSchedulesAndShields(store: store, resetLearningMonitors: true, now: now)
            return
        }

        // 4. Shared budget warning
        if raw == NudgeConstants.sharedBudgetWarnEventName.rawValue {
            NudgeNotifications.sendWarning(
                title: "Noch \(config.sharedBudget.warningBeforeMinutes) Min. im Tagesbudget",
                body: "Dein gemeinsames Bildschirmzeit-Budget ist fast aufgebraucht."
            )
            store.mutateRuntimeState(now: now) { state in
                state.appendEvent("Vorwarnung: Gemeinsames Budget", date: now)
            }
            return
        }

        // 5. Shared budget limit reached
        if raw == NudgeConstants.sharedBudgetLimitEventName.rawValue {
            store.mutateRuntimeState(now: now) { state in
                state.sharedBudgetLimitReached = true
                state.appendEvent("Gemeinsames Budget erreicht", date: now)
            }
            NudgeEngine.recomputeAndApplyShields(store: store, now: now)
            NudgeNotifications.sendWarning(
                title: "Tagesbudget erreicht",
                body: "Deine \(config.sharedBudget.dailyLimitMinutes) Minuten Gesamtbudget sind aufgebraucht."
            )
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

        // 7. Per-rule learning-app unlock reached (e.g., Korean app -> unlocks this specific rule)
        if raw.hasPrefix("rule_learn_goal_"),
           let id = UUID(uuidString: String(raw.dropFirst(16))),
           let rule = config.rules.first(where: { $0.id == id }) {
            // Immediately stop the learning monitor so it can NEVER fire in a loop!
            DeviceActivityCenter().stopMonitoring([NudgeConstants.ruleLearningActivityName(forRuleID: id)])

            // Idempotency guard: only unlock & notify if the rule is STILL shielded right now
            let currentState = store.loadRuntimeState(now: now)
            guard NudgeEngine.isRuleCurrentlyShielded(rule, config: config, state: currentState, now: now) else {
                return
            }

            let reward = rule.unlockPolicy.extensionMinutes
            let required = rule.unlockPolicy.learningRequiredMinutes
            store.mutateRuntimeState(now: now) { state in
                state.earnedCountByEarnRule[id, default: 0] += 1
                state.appendEvent("Lernzeit geschafft: +\(reward) Min. für \(rule.name)", date: now)
            }

            NudgeEngine.grantTemporaryUnlock(
                for: .rule(rule.id),
                minutes: reward,
                reason: "Lernzeit (\(required) Min.)",
                countAsExtension: false,
                store: store,
                now: now
            )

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
