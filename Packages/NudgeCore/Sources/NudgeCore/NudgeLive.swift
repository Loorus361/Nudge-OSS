import ActivityKit
import Foundation

public struct NudgeTimeAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public let name: String
        public let estimate: TimeEstimate
        public let updated: Date
    }

    public let ruleID: UUID
    public let periodKey: String
}

public enum NudgeLive {
    private typealias TimerActivity = Activity<NudgeTimeAttributes>
    private typealias Content = ActivityContent<NudgeTimeAttributes.ContentState>

    public static var currentID: UUID? {
        TimerActivity.activities.first(where: { $0.activityState == .active || $0.activityState == .stale })?.attributes.ruleID
    }

    private static func content(for id: UUID, key: String, now: Date) -> Content? {
        let config = NudgeStore.shared.loadConfiguration()
        let state = NudgeStore.shared.loadRuntimeState(now: now)
        guard let rule = config.rules.first(where: { $0.id == id }), rule.periodKey(at: now) == key,
              let end = rule.period(at: now)?.endDate(at: now),
              let estimate = NudgeEngine.estimate(for: rule, config: config, state: state, now: now),
              estimate.remaining > 0 else { return nil }
        return Content(state: .init(name: rule.name, estimate: estimate, updated: now),
                       staleDate: min(end, now.addingTimeInterval(30 * 60)))
    }

    public static func stop(_ id: UUID? = nil) async {
        for activity in TimerActivity.activities where id == nil || activity.attributes.ruleID == id {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    @MainActor
    public static func start(_ id: UUID) async throws -> Bool {
        let now = Date()
        guard let rule = NudgeStore.shared.loadConfiguration().rules.first(where: { $0.id == id }),
              let key = rule.periodKey(at: now), let value = content(for: id, key: key, now: now) else {
            await stop(id)
            return false
        }
        for activity in TimerActivity.activities {
            if activity.attributes.ruleID == id && activity.attributes.periodKey == key {
                await activity.update(value)
                return true
            }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        _ = try TimerActivity.request(attributes: .init(ruleID: id, periodKey: key), content: value, pushType: nil)
        return true
    }

    // Only the app or a user-triggered LiveActivityIntent starts an activity.
    // Screen Time callbacks refresh existing activities, never a wall-clock countdown.
    public static func refresh() {
        Task {
            for activity in TimerActivity.activities {
                let attributes = activity.attributes
                if let updated = content(for: attributes.ruleID, key: attributes.periodKey, now: Date()) {
                    if activity.content.state.estimate != updated.state.estimate || activity.content.state.name != updated.state.name {
                        await activity.update(updated)
                    }
                } else {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }
}
