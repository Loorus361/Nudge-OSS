import Foundation
import DeviceActivity
import FamilyControls
import ManagedSettings

extension NudgeConstants {
    public static var learningDay: DeviceActivityName { DeviceActivityName("learning_day") }
    public static var learningBonus: DeviceActivityName { DeviceActivityName("learning_bonus") }
}

extension NudgeEngine {
    // Events report confirmed milestones. A combined selection avoids double
    // counting overlapping learning apps. Daily and post-lock clocks are separate.
    static func syncLearningDay(config: AppConfiguration, store: NudgeStore, center: DeviceActivityCenter,
                                schedule: DeviceActivitySchedule, now: Date) {
        let activity = NudgeConstants.learningDay
        guard config.rules.contains(where: \.tracksLearning) else {
            if center.activities.contains(activity) { center.stopMonitoring([activity]) }
            return
        }
        let apps = config.dailyLearningSelection
        let steps = Array(1...15) + Array(stride(from: 20, through: 120, by: 5))
            + Array(stride(from: 135, through: 360, by: 15))
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for minute in steps {
            events[.init("daily_\(minute)")] = DeviceActivityEvent(
                applications: apps.applicationTokens, categories: apps.categoryTokens, webDomains: apps.webDomainTokens,
                threshold: DateComponents(minute: minute), includesPastActivity: true)
        }
        do {
            if center.events(for: activity) != events {
                try center.startMonitoring(activity, during: schedule, events: events)
            }
            store.mutateRuntimeState(now: now) {
                $0.learningTrackingFailed = nil
                $0.recordLearning(minutes: 0)
            }
        } catch {
            store.mutateRuntimeState(now: now) { $0.learningTrackingFailed = true }
        }
    }

    static func runningBonusIsValid(_ reset: LearningReset, config: AppConfiguration, center: DeviceActivityCenter) -> Bool {
        guard let rule = config.rules.first(where: { $0.id == reset.ruleID }), rule.canUseLearningReset,
              let event = center.events(for: NudgeConstants.learningBonus).values.first else { return false }
        let targets = rule.selection
        return event.applications == targets.applicationTokens && event.categories == targets.categoryTokens
            && event.webDomains == targets.webDomainTokens
    }

    public static func redeemLearningCredit(for id: UUID, store: NudgeStore = .shared, now: Date = Date()) -> Bool {
        let config = store.loadConfiguration()
        guard let rule = config.rules.first(where: { $0.id == id }),
              store.loadRuntimeState(now: now).canRedeemLearningCredit(for: rule, in: config, now: now)
        else { return false }

        let center = DeviceActivityCenter()
        let apps = rule.selection
        let events = usageEvents(for: apps, total: rule.learningReward(at: now),
                                 prefix: "learned-" + DailyRuntimeState.todayKey(for: now), includesPast: false)
        let schedule = DeviceActivitySchedule(intervalStart: DateComponents(hour: 0, minute: 0),
                                              intervalEnd: DateComponents(hour: 23, minute: 59), repeats: false)
        // Never consume a credit or lift the shield without an installed end event.
        do {
            try center.startMonitoring(NudgeConstants.learningBonus, during: schedule, events: events)
        } catch { return false }

        var granted = false
        store.mutateRuntimeState(now: now) { state in
            granted = state.redeemLearningCredit(for: rule, in: config, now: now)
        }
        guard granted else {
            center.stopMonitoring([NudgeConstants.learningBonus])
            return false
        }
        center.stopMonitoring([NudgeConstants.ruleLearningActivityName(forRuleID: id)])
        recomputeAndApplyShields(store: store, now: now)
        return true
    }
}
