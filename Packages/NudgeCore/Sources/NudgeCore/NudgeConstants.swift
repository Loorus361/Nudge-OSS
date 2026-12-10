import Foundation
import ManagedSettings
import DeviceActivity

public enum NudgeConstants {
    public static let appGroupID = "group.org.example.Nudge"
    public static let urlScheme = "nudge"
    public static var shieldStoreName: ManagedSettingsStore.Name {
        ManagedSettingsStore.Name("nudge.shields")
    }
    public static let unlockNotificationCategory = "NUDGE_UNLOCK_CATEGORY"
    public static let unlockDeepLinkHost = "unlock"

    public static func activityName(forRuleID id: UUID) -> DeviceActivityName {
        DeviceActivityName("rule_\(id.uuidString)")
    }

    public static func limitEventName(forRuleID id: UUID) -> DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("limit_\(id.uuidString)")
    }

    public static func warnEventName(forRuleID id: UUID) -> DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("warn_\(id.uuidString)")
    }

    public static func unlockActivityName(forRuleID id: UUID) -> DeviceActivityName {
        DeviceActivityName("unlock_\(id.uuidString)")
    }

    public static func unlockEndEventName(forRuleID id: UUID) -> DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("unlock_end_\(id.uuidString)")
    }

    public static var sharedBudgetActivityName: DeviceActivityName {
        DeviceActivityName("shared_budget")
    }
    public static var sharedBudgetLimitEventName: DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("shared_budget_limit")
    }
    public static var sharedBudgetWarnEventName: DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("shared_budget_warn")
    }
    public static var sharedBudgetUnlockActivityName: DeviceActivityName {
        DeviceActivityName("shared_budget_unlock")
    }
    public static var sharedBudgetUnlockEndEventName: DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("shared_budget_unlock_end")
    }

    public static func earnActivityName(forEarnRuleID id: UUID) -> DeviceActivityName {
        DeviceActivityName("earn_\(id.uuidString)")
    }

    public static func earnGoalEventName(forEarnRuleID id: UUID) -> DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("earn_goal_\(id.uuidString)")
    }

    public static func ruleLearningActivityName(forRuleID id: UUID) -> DeviceActivityName {
        DeviceActivityName("rule_learn_\(id.uuidString)")
    }

    public static func ruleLearningGoalEventName(forRuleID id: UUID) -> DeviceActivityEvent.Name {
        DeviceActivityEvent.Name("rule_learn_goal_\(id.uuidString)")
    }
}
