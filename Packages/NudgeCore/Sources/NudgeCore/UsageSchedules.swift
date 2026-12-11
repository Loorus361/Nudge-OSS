import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

extension NudgeEngine {
    // One daily schedule per window, independent of how many weekdays it covers.
    // The monitor checks the actual weekday before accepting any event.
    public static func periodActivity(_ rule: ScreenTimeRule, _ period: WeekPeriod) -> DeviceActivityName {
        if rule.weeklyPlan == nil { return NudgeConstants.activityName(forRuleID: rule.id) }
        return DeviceActivityName("plan_\(rule.id)_\(period.id)")
    }

    static func usageEvents(for selection: FamilyActivitySelection, total: Int, warning: Int = 0,
                            prefix: String, includesPast: Bool) -> [DeviceActivityEvent.Name: DeviceActivityEvent] {
        guard total > 0 else { return [:] }
        let step = total > 90 ? 5 : total > 30 ? 2 : 1
        var checkpoints = Set(stride(from: step, to: total, by: step))
        checkpoints.formUnion(max(1, total - 5)...total)
        if warning > 0 && warning < total { checkpoints.insert(total - warning) }
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for minute in checkpoints {
            events[.init("\(prefix):\(total):\(minute)")] = DeviceActivityEvent(
                applications: selection.applicationTokens, categories: selection.categoryTokens,
                webDomains: selection.webDomainTokens, threshold: DateComponents(minute: minute),
                includesPastActivity: includesPast)
        }
        return events
    }

    static func installRuleSchedules(_ config: AppConfiguration, state: DailyRuntimeState,
                                     center: DeviceActivityCenter, fullDay: DeviceActivitySchedule,
                                     store: NudgeStore, now: Date) {
        var failures = Set<UUID>()
        for rule in config.rules where rule.isEnabled && rule.hasTargets {
            if let zone = rule.zoneID, !state.activeZoneIDs.contains(zone) { continue }
            for period in rule.periods {
                let name = periodActivity(rule, period)
                let schedule = period.window.enabled ? DeviceActivitySchedule(
                    intervalStart: period.window.startDateComponents,
                    intervalEnd: period.window.endDateComponents, repeats: true) : fullDay
                let events = rule.hasMeasuredTargets ? usageEvents(for: rule.selection, total: period.limit,
                    warning: rule.warningBeforeMinutes, prefix: "usage", includesPast: true) : [:]
                if center.schedule(for: name) == schedule && center.events(for: name) == events { continue }
                do {
                    try center.startMonitoring(name, during: schedule, events: events)
                } catch {
                    failures.insert(rule.id)
                }
            }
        }
        store.mutateRuntimeState(now: now) { $0.failedSchedules = failures.isEmpty ? nil : failures }
    }
}
