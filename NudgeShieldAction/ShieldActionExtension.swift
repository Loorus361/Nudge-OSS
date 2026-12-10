import Foundation
import ManagedSettings
import NudgeCore

final class ShieldActionExtension: ShieldActionDelegate {

    override func handle(
        action: ShieldAction,
        for application: ApplicationToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, application: application, category: nil, webDomain: nil, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for webDomain: WebDomainToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, application: nil, category: nil, webDomain: webDomain, completionHandler: completionHandler)
    }

    override func handle(
        action: ShieldAction,
        for category: ActivityCategoryToken,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        handleAction(action, application: nil, category: category, webDomain: nil, completionHandler: completionHandler)
    }

    private func handleAction(
        _ action: ShieldAction,
        application: ApplicationToken?,
        category: ActivityCategoryToken?,
        webDomain: WebDomainToken?,
        completionHandler: @escaping (ShieldActionResponse) -> Void
    ) {
        switch action {
        case .primaryButtonPressed:
            completionHandler(.close)

        case .secondaryButtonPressed:
            let store = NudgeStore.shared
            let match = NudgeEngine.matchingShieldedTarget(
                application: application,
                category: category,
                webDomain: webDomain,
                store: store
            )

            guard let match, match.policy.allowUnlock else {
                completionHandler(.close)
                return
            }
            if let maxExt = match.policy.maxExtensionsPerDay, match.extensionsToday >= maxExt {
                completionHandler(.close)
                return
            }

            store.mutateRuntimeState { state in
                state.pendingUnlockTarget = match.target
            }

            if #available(iOS 26.5, *) {
                // Opens Nudge directly in the foreground without needing a notification detour!
                completionHandler(.openParentalControlsApp)
            } else {
                NudgeNotifications.sendUnlockPrompt(
                    title: "Hürde starten · \(match.title)",
                    body: "Tippe hier, um +\(match.policy.extensionMinutes) Min. über Nudge freizuschalten.",
                    target: match.target
                )
                completionHandler(.defer)
            }

        default:
            completionHandler(.close)
        }
    }
}
