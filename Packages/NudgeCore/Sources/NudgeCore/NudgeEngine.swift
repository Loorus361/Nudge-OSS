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
        return rule.period(at: now) != nil
    }

    public static func isSharedBudgetInScope(
        _ config: AppConfiguration,
        activeZoneIDs: Set<UUID>,
        now: Date = Date()
    ) -> Bool {
        guard config.sharedBudget.isEnabled, config.sharedBudget.dailyLimitMinutes > 0 else {
            return false
        }
        if let requiredZoneID = config.sharedBudget.zoneID, !activeZoneIDs.contains(requiredZoneID) {
            return false
        }
        return !sharedBudgetRules(in: config, activeZoneIDs: activeZoneIDs, now: now).isEmpty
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
        if case .blocked = status(of: rule, config: config, state: state, now: now) { return true }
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

        defer { NudgeLive.refresh() }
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
    /// Keep learning progress unless that specific goal changed. Window callbacks
    /// update dependent monitors without re-registering the schedule that fired.
    public static func syncSchedulesAndShields(
        store: NudgeStore = .shared,
        changedGoals: Set<UUID> = [],
        dependenciesOnly: Bool = false,
        now: Date = Date()
    ) {
        let config = store.loadConfiguration()
        var state = store.mutateRuntimeState(now: now) { $0.expireBonuses(in: config, now: now) }
        let center = DeviceActivityCenter()

        // Preserve active temporary unlock monitors AND (unless config changed) in-progress learning monitors!
        var preservedActivities = Set(
            state.activeUsageUnlockRuleIDs.map { NudgeConstants.unlockActivityName(forRuleID: $0) }
        )
        if state.activeSharedBudgetUsageUnlock {
            preservedActivities.insert(NudgeConstants.sharedBudgetUnlockActivityName)
        }

        for rule in config.rules where rule.isEnabled && rule.hasTargets {
            if let zone = rule.zoneID, !state.activeZoneIDs.contains(zone) { continue }
            for period in rule.periods { preservedActivities.insert(periodActivity(rule, period)) }
        }
        preservedActivities.insert(NudgeConstants.learningDay)
        preservedActivities.insert(NudgeConstants.sharedBudgetActivityName)
        if let reset = state.learningReset, reset.active {
            if runningBonusIsValid(reset, config: config, center: center) {
                preservedActivities.insert(NudgeConstants.learningBonus)
            } else {
                state = store.mutateRuntimeState(now: now) { $0.learningReset?.active = false }
            }
        }

        let activeLearningRuleIDs = Set(
            config.rules
                .filter { rule in
                    rule.isEnabled
                        && rule.permitsUnlock(at: now)
                        && rule.unlockPolicy.allowLearningApp
                        && rule.unlockPolicy.hasLearningApps
                        && rule.unlockPolicy.learningRequiredMinutes > 0
                        && status(of: rule, config: config, state: state, now: now) == .blocked(.rule(rule.id))
                }
                .map(\.id)
        )

        let running = Set(center.activities)
        for id in activeLearningRuleIDs.subtracting(changedGoals) {
            let name = NudgeConstants.ruleLearningActivityName(forRuleID: id)
            let period = config.rules.first { $0.id == id }?.period(at: now)?.id
            if let period, running.contains(name),
               center.events(for: name).keys.contains(where: { $0.rawValue.hasPrefix("session_\(period)_") }) {
                preservedActivities.insert(name)
            }
        }

        let activitiesToStop = running.filter { activity in
            if dependenciesOnly && !activity.rawValue.hasPrefix("rule_learn_")
                && !activity.rawValue.hasPrefix("unlock_") && activity != NudgeConstants.learningBonus { return false }
            return !preservedActivities.contains(activity)
        }
        if !activitiesToStop.isEmpty {
            center.stopMonitoring(Array(activitiesToStop))
        }

        let fullDaySchedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: 0, minute: 0),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )

        if !dependenciesOnly {
            syncLearningDay(config: config, store: store, center: center, schedule: fullDaySchedule, now: now)
            installRuleSchedules(config, state: state, center: center, fullDay: fullDaySchedule, store: store, now: now)
        }

        let sharedName = NudgeConstants.sharedBudgetActivityName
        var needsShared = false
        // 2. Shared Daily Budget
        if isSharedBudgetInScope(config, activeZoneIDs: state.activeZoneIDs, now: now) {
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
                var targets = FamilyActivitySelection()
                targets.applicationTokens = apps
                targets.categoryTokens = cats
                targets.webDomainTokens = webs
                let limit = config.sharedBudget.dailyLimitMinutes
                let events = usageEvents(for: targets, total: limit, warning: config.sharedBudget.warningBeforeMinutes,
                                         prefix: "shared", includesPast: true)
                needsShared = true
                if center.events(for: sharedName) != events {
                    do {
                        try center.startMonitoring(sharedName, during: fullDaySchedule, events: events)
                    } catch {
                        store.mutateRuntimeState(now: now) { $0.appendEvent("Tagesbudget konnte nicht gestartet werden.", date: now) }
                    }
                }
            }
        }
        if !needsShared && running.contains(sharedName) { center.stopMonitoring([sharedName]) }

        // A fresh session starts only once the individual limit is blocking.
        store.mutateRuntimeState(now: now) { current in
            current.learningProgress = current.learningProgress?.filter {
                preservedActivities.contains(NudgeConstants.ruleLearningActivityName(forRuleID: $0.key))
            }
        }
        for rule in config.rules where activeLearningRuleIDs.contains(rule.id) {
            let activity = NudgeConstants.ruleLearningActivityName(forRuleID: rule.id)
            guard !preservedActivities.contains(activity) else { continue }
            let apps = rule.unlockPolicy.learningSelection
            guard let period = rule.period(at: now) else { continue }
            let session = "\(period.id)_\(UUID())"
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            for minute in 1...rule.unlockPolicy.learningRequiredMinutes {
                events[.init("session_\(session)_\(minute)")] = DeviceActivityEvent(
                    applications: apps.applicationTokens, categories: apps.categoryTokens, webDomains: apps.webDomainTokens,
                    threshold: DateComponents(minute: minute), includesPastActivity: false)
            }
            do {
                try center.startMonitoring(activity, during: fullDaySchedule, events: events)
            } catch {
                store.mutateRuntimeState(now: now) { st in
                    st.appendEvent("Lernzeit für \(rule.name) konnte nicht gestartet werden.", date: now)
                }
            }
        }

        // 4. Legacy global Earn Rules (kept for backward compatibility if any exist)
        for earnRule in config.earnRules where !dependenciesOnly && earnRule.isEnabled && earnRule.hasLearningApps && earnRule.requiredMinutes > 0 {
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

    /// Count new usage only, starting when the user earns the extension.
    @discardableResult
    public static func grantTemporaryUnlock(
        for target: UnlockTarget,
        minutes: Int,
        reason: String,
        countAsExtension: Bool,
        learningGoal: Bool = false,
        store: NudgeStore = .shared,
        now: Date = Date()
    ) -> Bool {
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
            guard let rule = config.rules.first(where: { $0.id == ruleID }) else { return false }
            guard status(of: rule, config: config, state: store.loadRuntimeState(now: now), now: now) == .blocked(target) else { return false }
            guard rule.permitsUnlock(at: now) else { return false }
            let sel = rule.selection
            let activity = NudgeConstants.unlockActivityName(forRuleID: ruleID)
            if rule.hasMeasuredTargets {
                let events = usageEvents(for: sel, total: safeMinutes, prefix: "extra-\(UUID())", includesPast: false)
                do {
                    try center.startMonitoring(activity, during: fullDayOnce, events: events)
                } catch {
                    store.mutateRuntimeState(now: now) { state in
                        state.appendEvent("Freischaltung für \(rule.name) konnte nicht gestartet werden.", date: now)
                    }
                    return false
                }
            }

            var granted = false
            store.mutateRuntimeState(now: now) { state in
                guard status(of: rule, config: config, state: state, now: now) == .blocked(target) else { return }
                guard rule.permitsUnlock(at: now) else { return }
                if countAsExtension {
                    guard canStartChallenge(for: target, config: config, state: state, now: now) else { return }
                    let level = rule.offer(in: state, now: now).level
                    if state.repeatsByRule == nil { state.repeatsByRule = [:] }
                    state.repeatsByRule?[rule.id] = RepeatHistory(level: level)
                    state.extensionsUsedByRule[ruleID, default: 0] += 1
                    state.totalExtensionsToday += 1
                }
                if learningGoal { state.earnedCountByEarnRule[ruleID, default: 0] += 1 }
                state.learningProgress?[ruleID] = nil
                if state.bonusUsage == nil { state.bonusUsage = [:] }
                state.bonusUsage?[ruleID] = UsageMeter(key: rule.periodKey(at: now) ?? state.dayKey, total: safeMinutes)
                if rule.hasMeasuredTargets {
                    state.temporaryUnlockUntilByRule[ruleID] = fallbackExpiry
                    state.activeUsageUnlockRuleIDs.insert(ruleID)
                } else {
                    state.temporaryUnlockUntilByRule[ruleID] = now.addingTimeInterval(Double(safeMinutes) * 60)
                    state.activeUsageUnlockRuleIDs.remove(ruleID)
                }
                state.pendingUnlockTarget = nil
                state.appendEvent("\(rule.name): +\(safeMinutes) Min. (\(reason))", date: now)
                granted = true
            }
            guard granted else { return false }
            center.stopMonitoring([NudgeConstants.ruleLearningActivityName(forRuleID: ruleID)])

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

            guard !apps.isEmpty || !cats.isEmpty || !webs.isEmpty else { return false }
            var targets = FamilyActivitySelection()
            targets.applicationTokens = apps
            targets.categoryTokens = cats
            targets.webDomainTokens = webs
            let events = usageEvents(for: targets, total: safeMinutes, prefix: "sharedExtra-\(UUID())", includesPast: false)
            do {
                try center.startMonitoring(NudgeConstants.sharedBudgetUnlockActivityName, during: fullDayOnce, events: events)
            } catch { return false }
            store.mutateRuntimeState(now: now) { state in
                if countAsExtension {
                    state.totalExtensionsToday += 1
                }
                state.sharedUsage = UsageMeter(key: "extra", total: safeMinutes)
                state.sharedBudgetUnlockUntil = fallbackExpiry
                state.activeSharedBudgetUsageUnlock = true
                state.pendingUnlockTarget = nil
                state.appendEvent("Gesamtbudget: +\(safeMinutes) Min. (\(reason))", date: now)
            }

        }

        recomputeAndApplyShields(store: store, now: now)
        return true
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
                if status(of: rule, config: config, state: state, now: now) == .blocked(.sharedBudget) {
                    return (
                        .sharedBudget,
                        "Gemeinsames Tagesbudget",
                        config.sharedBudget.unlockPolicy,
                        state.totalExtensionsToday
                    )
                }
                var policy = rule.unlockPolicy
                policy.allowUnlock = rule.permitsUnlock(at: now)
                policy.extensionMinutes = rule.offer(in: state, now: now).minutes
                return (
                    .rule(rule.id),
                    rule.name,
                    policy,
                    state.extensionsUsedByRule[rule.id] ?? 0
                )
            }
        }

        if canStartChallenge(for: .sharedBudget, config: config, state: state, now: now) {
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
