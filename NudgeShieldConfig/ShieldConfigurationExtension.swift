import Foundation
import ManagedSettings
import ManagedSettingsUI
import UIKit
import NudgeCore

final class ShieldConfigurationExtension: ShieldConfigurationDataSource {

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration(
            appName: application.localizedDisplayName,
            application: application.token,
            category: nil,
            webDomain: nil
        )
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration(
            appName: application.localizedDisplayName ?? category.localizedDisplayName,
            application: application.token,
            category: category.token,
            webDomain: nil
        )
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration(
            appName: webDomain.domain,
            application: nil,
            category: nil,
            webDomain: webDomain.token
        )
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration(
            appName: webDomain.domain ?? category.localizedDisplayName,
            application: nil,
            category: category.token,
            webDomain: webDomain.token
        )
    }

    private func makeConfiguration(
        appName: String?,
        application: ApplicationToken?,
        category: ActivityCategoryToken?,
        webDomain: WebDomainToken?
    ) -> ShieldConfiguration {
        let store = NudgeStore.shared
        let match = NudgeEngine.matchingShieldedTarget(
            application: application,
            category: category,
            webDomain: webDomain,
            store: store
        )

        let titleText = match?.title ?? (appName ?? "Pause")
        var subtitleLines: [String] = []

        if let match {
            if match.extensionsToday > 0 {
                subtitleLines.append("Limit erreicht · Heute schon \(match.extensionsToday)x verlängert.")
            } else {
                subtitleLines.append("Dein Limit ist für jetzt erreicht. Brauchst du das gerade wirklich?")
            }

            if !match.policy.allowUnlock {
                subtitleLines.append("Freischaltung ist für diese Regel deaktiviert.")
            } else if let maxExt = match.policy.maxExtensionsPerDay, match.extensionsToday >= maxExt {
                subtitleLines.append("Maximale Verlängerungen (\(maxExt)) für heute erreicht.")
            }
        } else {
            subtitleLines.append("Diese App ist aktuell über Nudge pausiert.")
        }

        if let match, match.policy.allowUnlock, match.policy.allowLearningApp, match.policy.hasLearningApps {
            subtitleLines.append("Oder: \(match.policy.learningRequiredMinutes) Min. Lern-App nutzen → +\(match.policy.extensionMinutes) Min.")
        }

        let canUnlock: Bool = {
            guard let match, match.policy.allowUnlock else { return false }
            if let maxExt = match.policy.maxExtensionsPerDay, match.extensionsToday >= maxExt {
                return false
            }
            return true
        }()

        let petrolColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.294, green: 0.647, blue: 0.686, alpha: 1.0)
                : UIColor(red: 0.122, green: 0.357, blue: 0.388, alpha: 1.0)
        }
        let amberColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.96, green: 0.64, blue: 0.38, alpha: 1.0)
                : UIColor(red: 0.82, green: 0.45, blue: 0.20, alpha: 1.0)
        }

        let secondaryButton: ShieldConfiguration.Label? = canUnlock
            ? ShieldConfiguration.Label(
                text: "+\(match?.policy.extensionMinutes ?? 10) Min. · Hürde",
                color: amberColor
            )
            : nil

        let icon = UIImage(systemName: "pause.circle.fill")?
            .withTintColor(petrolColor, renderingMode: .alwaysOriginal)

        return ShieldConfiguration(
            backgroundBlurStyle: .systemThickMaterial,
            backgroundColor: UIColor.systemBackground.withAlphaComponent(0.85),
            icon: icon,
            title: ShieldConfiguration.Label(text: titleText, color: .label),
            subtitle: ShieldConfiguration.Label(
                text: subtitleLines.joined(separator: "\n"),
                color: .secondaryLabel
            ),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Okay, schließen", color: .white),
            primaryButtonBackgroundColor: petrolColor,
            secondaryButtonLabel: secondaryButton
        )
    }
}
