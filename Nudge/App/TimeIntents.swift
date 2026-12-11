import AppIntents
import NudgeCore
import Foundation

struct NudgeRuleEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Nudge-Regel")
    static let defaultQuery = RuleQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { .init(title: "\(name)") }

    struct RuleQuery: EntityQuery {
        func suggestedEntities() async throws -> [NudgeRuleEntity] {
            NudgeStore.shared.loadConfiguration().rules.filter(\.hasMeasuredTargets)
                .map { NudgeRuleEntity(id: $0.id, name: $0.name) }
        }

        func entities(for identifiers: [UUID]) async throws -> [NudgeRuleEntity] {
            try await suggestedEntities().filter { identifiers.contains($0.id) }
        }
    }
}

struct StartRemainingTime: LiveActivityIntent {
    static let title: LocalizedStringResource = "Restzeit anzeigen"
    static let description = IntentDescription("Zeigt die geschätzte Restzeit einer aktiven Nudge-Regel in der Dynamic Island.")
    @Parameter(title: "Regel") var rule: NudgeRuleEntity

    func perform() async throws -> some IntentResult {
        _ = try await NudgeLive.start(rule.id)
        return .result()
    }
}

struct EndRemainingTime: LiveActivityIntent {
    static let title: LocalizedStringResource = "Restzeit ausblenden"
    @Parameter(title: "Regel") var rule: NudgeRuleEntity

    func perform() async throws -> some IntentResult {
        await NudgeLive.stop(rule.id)
        return .result()
    }
}

struct TimeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartRemainingTime(), phrases: ["Restzeit mit \(.applicationName) anzeigen"],
                    shortTitle: "Restzeit anzeigen", systemImageName: "hourglass")
        AppShortcut(intent: EndRemainingTime(), phrases: ["Restzeit mit \(.applicationName) ausblenden"],
                    shortTitle: "Restzeit ausblenden", systemImageName: "hourglass.bottomhalf.filled")
    }
}
