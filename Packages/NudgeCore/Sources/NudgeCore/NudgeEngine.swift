import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

/// Central Screen Time orchestration engine shared between the Main App
/// and all Screen Time Extensions (DeviceActivityMonitor, ShieldConfiguration, ShieldAction).
public enum NudgeEngine {

    // MARK: - Scope Evaluation

    public static func isRuleInScope(
        _ rule: ScreenTimeRule,
        activeZoneIDs: Set<UUID>,
        now: Date = Date()
    ) -> Bool {
        guard rule.isEnabled, rule.hasTargets else { return false }
        if let requiredZoneID = rule.zoneID, !activeZoneIDs.contains(requiredZoneID) {
            return false
        }
        return rule.timeWindow.isCurrentlyActive(at: now)
    }

    public static func isSharedBudgetInScope(
        _ config: AppConfiguration,
        activeZoneIDs: Set<UUID>
    ) -> Bool {
        guard config.sharedBudget.isEnabled, config.sharedBudget.dailyLimitMinutes > 0 else {
            return false
        }
        if let requiredZoneID = config.sharedBudget.zoneID, !activeZoneIDs.contains(requiredZoneID) {
            return false
        }
        return !sharedBudgetRules(in: config, activeZoneIDs: activeZoneIDs).isEmpty
    }

    public static func sharedBudgetRules(
        in config: AppConfiguration,
        activeZoneIDs: Set<UUID>,
        now: Date = Date()
    ) -> [ScreenTimeRule] {
        config.rules.filter { rule in
            rule.includeInSharedBudget && isRuleInScope(rule, activeZoneIDs: activeZoneIDs, now: now)
        }
    }

    public static func isRuleCurrentlyShielded(
        _ rule: ScreenTimeRule,
        config: AppConfiguration,
        state: DailyRuntimeState,
        now: Date = Date()
    ) -> Bool {
        guard isRuleInScope(rule, activeZoneIDs: state.activeZoneIDs, now: now) else {
            return false
        }

        // Check shared budget lock first
        let blockedBySharedBudget: Bool = {
            guard rule.includeInSharedBudget,
                  isSharedBudgetInScope(config, activeZoneIDs: state.activeZoneIDs),
                  state.sharedBudgetLimitReached else {
                return false
            }
            return !state.isSharedBudgetTemporarilyUnlocked(now: now)
                && !state.isRuleTemporarilyUnlocked(rule.id, now: now)
        }()

        if blockedBySharedBudget {
            return true
        }

        // Individual rule: either instant block (dailyLimitMinutes == 0) or limit reached today
        let ruleLimitTriggered = rule.dailyLimitMinutes == 0 || state.limitReachedRuleIDs.contains(rule.id)
        if ruleLimitTriggered {
            return !state.isRuleTemporarilyUnlocked(rule.id, now: now)
        }

        return false
    }

    // MARK: - Deterministic Shield Application

    public static func recomputeAndApplyShields(
        store: NudgeStore = .shared,
        now: Date = Date()
    ) {
        let config = store.loadConfiguration()
        let state = store.loadRuntimeState(now: now)

        var blockedApps = Set<ApplicationToken>()
        var blockedCategories = Set<ActivityCategoryToken>()
        var blockedWebTokenDomains = Set<WebDomainToken>()
        var blockedCustomWebDomains = Set<WebDomain>()

        for rule in config.rules {
            guard isRuleCurrentlyShielded(rule, config: config, state: state, now: now) else {
                continue
            }
            let sel = rule.selection
            blockedApps.formUnion(sel.applicationTokens)
            blockedCategories.formUnion(sel.categoryTokens)
            blockedWebTokenDomains.formUnion(sel.webDomainTokens)
            for domain in rule.normalizedCustomDomains {
                blockedCustomWebDomains.insert(WebDomain(domain: domain))
            }
        }

        let managedStore = ManagedSettingsStore(named: NudgeConstants.shieldStoreName)
        managedStore.shield.applications = blockedApps.isEmpty ? nil : blockedApps
        managedStore.shield.applicationCategories = blockedCategories.isEmpty ? nil : .specific(blockedCategories)
        managedStore.shield.webDomains = blockedWebTokenDomains.isEmpty ? nil : blockedWebTokenDomains
        managedStore.shield.webDomainCategories = blockedCategories.isEmpty ? nil : .specific(blockedCategories)

        if blockedCustomWebDomains.isEmpty {
            managedStore.webContent.blockedByFilter = nil
        } else {
            managedStore.webContent.blockedByFilter = .specific(blockedCustomWebDomains)
        }
    }

    // MARK: - DeviceActivity Schedule Synchronization

    /// Synchronizes all DeviceActivity schedules & usage threshold events for active rules,
    /// shared budget, and per-rule learning-app unlocks.
    /// Pass `resetLearningMonitors: true` only when configuration changes or after a learning goal / unlock cycle finishes,
    /// so opening Nudge does NOT accidentally reset an in-progress learning timer.
    public static func syncSchedulesAndShields(
        store: NudgeStore = .shared,
        resetLearningMonitors: Bool = false,
        now: Date = Date()
    ) {
        let config = store.loadConfiguration()
        let state = store.loadRuntimeState(now: now)
        let center = DeviceActivityCenter()

        // Preserve active temporary unlock monitors AND (unless config changed) in-progress learning monitors!
        var preservedActivities = Set(
            state.activeUsageUnlockRuleIDs.map { NudgeConstants.unlockActivityName(forRuleID: $0) }
        )
        if state.activeSharedBudgetUsageUnlock {
            preservedActivities.insert(NudgeConstants.sharedBudgetUnlockActivityName)
        }

        let activeLearningRuleIDs = Set(
            config.rules
                .filter { rule in
                    rule.isEnabled
                        && rule.unlockPolicy.allowUnlock
                        && rule.unlockPolicy.allowLearningApp
                        && rule.unlockPolicy.hasLearningApps
                        && rule.unlockPolicy.learningRequiredMinutes > 0
                        && isRuleCurrentlyShielded(rule, config: config, state: state, now: now)
                }
                .map(\.id)
        )

        if !resetLearningMonitors {
            for id in activeLearningRuleIDs {
                let name = NudgeConstants.ruleLearningActivityName(forRuleID: id)
                if center.activities.contains(name) {
                    preservedActivities.insert(name)
                }
            }
        }

        let activitiesToStop = center.activities.filter { !preservedActivities.contains($0) }
        if !activitiesToStop.isEmpty {
            center.stopMonitoring(activitiesToStop)
        }

        let fullDaySchedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )

        // 1. Individual Rules
        for rule in config.rules where rule.isEnabled && rule.hasTargets {
            // Only monitor rules whose location zone is active (or rules without a zone)
            if let zoneID = rule.zoneID, !state.activeZoneIDs.contains(zoneID) {
                continue
            }

            let activityName = NudgeConstants.activityName(forRuleID: rule.id)
            let schedule: DeviceActivitySchedule
            if rule.timeWindow.enabled {
                schedule = DeviceActivitySchedule(
                    intervalStart: rule.timeWindow.startDateComponents,
                    intervalEnd: rule.timeWindow.endDateComponents,
                    repeats: true
                )
            } else {
                schedule = fullDaySchedule
            }

            let sel = rule.selection
            let hasMonitoredTokens = !sel.applicationTokens.isEmpty
                || !sel.categoryTokens.isEmpty
                || !sel.webDomainTokens.isEmpty

            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            if rule.dailyLimitMinutes > 0 && hasMonitoredTokens {
                events[NudgeConstants.limitEventName(forRuleID: rule.id)] = DeviceActivityEvent(
                    applications: sel.applicationTokens,
                    categories: sel.categoryTokens,
                    webDomains: sel.webDomainTokens,
                    threshold: DateComponents(minute: rule.dailyLimitMinutes)
                )

                if rule.warningBeforeMinutes > 0 && rule.dailyLimitMinutes > rule.warningBeforeMinutes {
                    let warnMinute = rule.dailyLimitMinutes - rule.warningBeforeMinutes
                    events[NudgeConstants.warnEventName(forRuleID: rule.id)] = DeviceActivityEvent(
                        applications: sel.applicationTokens,
                        categories: sel.categoryTokens,
                        webDomains: sel.webDomainTokens,
                        threshold: DateComponents(minute: warnMinute)
                    )
                }
            }

            do {
                try center.startMonitoring(activityName, during: schedule, events: events)
            } catch {
                // Schedule might fail if time window is < 15 min; fall back to full day schedule
                try? center.startMonitoring(activityName, during: fullDaySchedule, events: events)
            }
        }

        // 2. Shared Daily Budget
        if isSharedBudgetInScope(config, activeZoneIDs: state.activeZoneIDs) {
            let participating = sharedBudgetRules(in: config, activeZoneIDs: state.activeZoneIDs, now: now)
            var apps = Set<ApplicationToken>()
            var cats = Set<ActivityCategoryToken>()
            var webs = Set<WebDomainToken>()
            for rule in participating {
                let sel = rule.selection
                apps.formUnion(sel.applicationTokens)
                cats.formUnion(sel.categoryTokens)
                webs.formUnion(sel.webDomainTokens)
            }

            if !apps.isEmpty || !cats.isEmpty || !webs.isEmpty {
                var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
                let limit = config.sharedBudget.dailyLimitMinutes
                events[NudgeConstants.sharedBudgetLimitEventName] = DeviceActivityEvent(
                    applications: apps,
                    categories: cats,
                    webDomains: webs,
                    threshold: DateComponents(minute: limit)
                )
                let warnBefore = config.sharedBudget.warningBeforeMinutes
                if warnBefore > 0 && limit > warnBefore {
                    events[NudgeConstants.sharedBudgetWarnEventName] = DeviceActivityEvent(
                        applications: apps,
                        categories: cats,
                        webDomains: webs,
                        threshold: DateComponents(minute: limit - warnBefore)
                    )
                }
                try? center.startMonitoring(
                    NudgeConstants.sharedBudgetActivityName,
                    during: fullDaySchedule,
                    events: events
                )
            }
        }

        // 3. Per-Rule Learning-App Unlocks (e.g., 5 Min. Koreanisch -> unlocks THIS rule)
        // Uses `includesPastActivity: false` so it counts fresh learning minutes from right now,
        // and only starts if not already preserved (so opening Nudge doesn't reset progress).
        for rule in config.rules where activeLearningRuleIDs.contains(rule.id) {
            let activityName = NudgeConstants.ruleLearningActivityName(forRuleID: rule.id)
            if preservedActivities.contains(activityName) {
                continue
            }

            let sel = rule.unlockPolicy.learningSelection
            let requiredMinutes = rule.unlockPolicy.learningRequiredMinutes

            let event = DeviceActivityEvent(
                applications: sel.applicationTokens,
                categories: sel.categoryTokens,
                webDomains: sel.webDomainTokens,
                threshold: DateComponents(minute: requiredMinutes),
                includesPastActivity: false
            )
            do {
                try center.startMonitoring(
                    activityName,
                    during: fullDaySchedule,
                    events: [NudgeConstants.ruleLearningGoalEventName(forRuleID: rule.id): event]
                )
            } catch {
                store.mutateRuntimeState(now: now) { st in
                    st.appendEvent("Lern-Monitor Fehler (\(rule.name)): \(error.localizedDescription)", date: now)
                }
            }
        }

        // 4. Legacy global Earn Rules (kept for backward compatibility if any exist)
        for earnRule in config.earnRules where earnRule.isEnabled && earnRule.hasLearningApps && earnRule.requiredMinutes > 0 {
            let sel = earnRule.learningSelection
            let earnedSoFar = state.earnedCountByEarnRule[earnRule.id] ?? 0
            let nextThresholdMinutes = (earnedSoFar + 1) * earnRule.requiredMinutes

            let event = DeviceActivityEvent(
                applications: sel.applicationTokens,
                categories: sel.categoryTokens,
                webDomains: sel.webDomainTokens,
                threshold: DateComponents(minute: nextThresholdMinutes)
            )
            try? center.startMonitoring(
                NudgeConstants.earnActivityName(forEarnRuleID: earnRule.id),
                during: fullDaySchedule,
                events: [NudgeConstants.earnGoalEventName(forEarnRuleID: earnRule.id): event]
            )
        }

        recomputeAndApplyShields(store: store, now: now)
    }

    // MARK: - Temporary Unlock Execution (after Nudge Challenge or Earn Goal)

    /// Grants a temporary unlock for `minutes` of active usage (tracked reliably in the background
    /// via `DeviceActivityEvent(..., includesPastActivity: false)` so even 5-10 min unlocks re-lock automatically).
    public static func grantTemporaryUnlock(
        for target: UnlockTarget,
        minutes: Int,
        reason: String,
        countAsExtension: Bool,
        store: NudgeStore = .shared,
        now: Date = Date()
    ) {
        let safeMinutes = max(1, minutes)
        let config = store.loadConfiguration()
        let center = DeviceActivityCenter()

        // Generous wall-clock safety cap (e.g., 4x the usage minutes or at least 2 hours)
        // so unused unlocks don't stay open indefinitely, while DeviceActivityEvent enforces exact usage minutes.
        let fallbackExpiry = now.addingTimeInterval(Double(max(safeMinutes * 4, 120)) * 60)

        let fullDayOnce = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: false
        )

        switch target {
        case .rule(let ruleID):
            guard let rule = config.rules.first(where: { $0.id == ruleID }) else { return }
            let sel = rule.selection

            store.mutateRuntimeState(now: now) { state in
                if countAsExtension {
                    state.extensionsUsedByRule[ruleID, default: 0] += 1
                    state.totalExtensionsToday += 1
                }
                state.temporaryUnlockUntilByRule[ruleID] = fallbackExpiry
                state.activeUsageUnlockRuleIDs.insert(ruleID)
                state.pendingUnlockTarget = nil
                state.appendEvent("\(rule.name): +\(safeMinutes) Min. (\(reason))", date: now)
            }

            let activity = NudgeConstants.unlockActivityName(forRuleID: ruleID)
            center.stopMonitoring([activity, NudgeConstants.ruleLearningActivityName(forRuleID: ruleID)])

            if !sel.applicationTokens.isEmpty || !sel.categoryTokens.isEmpty || !sel.webDomainTokens.isEmpty {
                let endEvent = DeviceActivityEvent(
                    applications: sel.applicationTokens,
                    categories: sel.categoryTokens,
                    webDomains: sel.webDomainTokens,
                    threshold: DateComponents(minute: safeMinutes),
                    includesPastActivity: false
                )
                try? center.startMonitoring(
                    activity,
                    during: fullDayOnce,
                    events: [NudgeConstants.unlockEndEventName(forRuleID: ruleID): endEvent]
                )
            } else {
                // Custom-domain-only rule: use exact wall-clock expiry
                store.mutateRuntimeState(now: now) { state in
                    state.temporaryUnlockUntilByRule[ruleID] = now.addingTimeInterval(Double(safeMinutes) * 60)
                    state.activeUsageUnlockRuleIDs.remove(ruleID)
                }
            }

        case .sharedBudget:
            let stateBefore = store.loadRuntimeState(now: now)
            let participating = sharedBudgetRules(in: config, activeZoneIDs: stateBefore.activeZoneIDs, now: now)
            var apps = Set<ApplicationToken>()
            var cats = Set<ActivityCategoryToken>()
            var webs = Set<WebDomainToken>()
            for rule in participating {
                let sel = rule.selection
                apps.formUnion(sel.applicationTokens)
                cats.formUnion(sel.categoryTokens)
                webs.formUnion(sel.webDomainTokens)
            }

            store.mutateRuntimeState(now: now) { state in
                if countAsExtension {
                    state.totalExtensionsToday += 1
                }
                state.sharedBudgetUnlockUntil = fallbackExpiry
                state.activeSharedBudgetUsageUnlock = true
                state.pendingUnlockTarget = nil
                state.appendEvent("Gesamtbudget: +\(safeMinutes) Min. (\(reason))", date: now)
            }

            center.stopMonitoring([NudgeConstants.sharedBudgetUnlockActivityName])
            if !apps.isEmpty || !cats.isEmpty || !webs.isEmpty {
                let endEvent = DeviceActivityEvent(
                    applications: apps,
                    categories: cats,
                    webDomains: webs,
                    threshold: DateComponents(minute: safeMinutes),
                    includesPastActivity: false
                )
                try? center.startMonitoring(
                    NudgeConstants.sharedBudgetUnlockActivityName,
                    during: fullDayOnce,
                    events: [NudgeConstants.sharedBudgetUnlockEndEventName: endEvent]
                )
            }
        }

        recomputeAndApplyShields(store: store, now: now)
    }

    // MARK: - Finding Matching Shielded Rule (for ShieldConfig / ShieldAction)

    public static func matchingShieldedTarget(
        application: ApplicationToken? = nil,
        category: ActivityCategoryToken? = nil,
        webDomain: WebDomainToken? = nil,
        store: NudgeStore = .shared,
        now: Date = Date()
    ) -> (target: UnlockTarget, title: String, policy: RuleUnlockPolicy, extensionsToday: Int)? {
        let config = store.loadConfiguration()
        let state = store.loadRuntimeState(now: now)

        for rule in config.rules {
            guard isRuleCurrentlyShielded(rule, config: config, state: state, now: now) else { continue }
            let sel = rule.selection
            let matchesApp = application.map { sel.applicationTokens.contains($0) } ?? false
            let matchesCat = category.map { sel.categoryTokens.contains($0) } ?? false
            let matchesWeb = webDomain.map { sel.webDomainTokens.contains($0) } ?? false
            if matchesApp || matchesCat || matchesWeb {
                // If shared budget is the reason this rule is blocked, point to shared budget if individual rule hasn't hit its own limit
                let individualHit = rule.dailyLimitMinutes == 0 || state.limitReachedRuleIDs.contains(rule.id)
                if !individualHit && rule.includeInSharedBudget && state.sharedBudgetLimitReached {
                    return (
                        .sharedBudget,
                        "Gemeinsames Tagesbudget",
                        config.sharedBudget.unlockPolicy,
                        state.totalExtensionsToday
                    )
                }
                return (
                    .rule(rule.id),
                    rule.name,
                    rule.unlockPolicy,
                    state.extensionsUsedByRule[rule.id] ?? 0
                )
            }
        }

        if state.sharedBudgetLimitReached {
            return (
                .sharedBudget,
                "Gemeinsames Tagesbudget",
                config.sharedBudget.unlockPolicy,
                state.totalExtensionsToday
            )
        }
        return nil
    }
}
