import Foundation
import SwiftUI
import FamilyControls
import UserNotifications
import NudgeCore

struct ActiveChallengeContext: Identifiable, Sendable {
    let id = UUID()
    let target: UnlockTarget?
    let title: String
    let extensionMinutes: Int
    let challenge: GeneratedChallenge
    let learningAlternativeMinutes: Int?
    let isTestMode: Bool
    let isEmergencySettingsUnlock: Bool
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var config: AppConfiguration
    var runtimeState: DailyRuntimeState
    var familyControlsStatus: AuthorizationStatus = AuthorizationCenter.shared.authorizationStatus
    var notificationStatus: UNAuthorizationStatus = .notDetermined
    var activeChallenge: ActiveChallengeContext?
    var showSettingsLockSheet = false
    var statusBannerMessage: String?

    let locationManager = LocationZoneManager()
    private let store = NudgeStore.shared

    init() {
        self.config = store.loadConfiguration()
        self.runtimeState = store.loadRuntimeState()
        self.locationManager.activeZoneIDs = self.runtimeState.activeZoneIDs

        self.locationManager.onZonesChanged = { [weak self] _ in
            self?.reloadStateFromStore()
        }
    }

    var isSettingsLocked: Bool {
        config.settingsLock.isLocked()
    }

    func onAppBecomeActive() {
        reloadStateFromStore()
        familyControlsStatus = AuthorizationCenter.shared.authorizationStatus
        locationManager.syncMonitoredZones(config.zones)
        Task {
            await refreshNotificationStatus()
        }
        NudgeEngine.syncSchedulesAndShields(store: store)

        // If the user tapped "Freischalten" on a Shield overlay, jump straight into the challenge!
        if let pending = runtimeState.pendingUnlockTarget, activeChallenge == nil {
            startUnlockChallenge(for: pending)
        }
    }

    func reloadStateFromStore() {
        config = store.loadConfiguration()
        runtimeState = store.loadRuntimeState()
    }

    // MARK: - Permissions

    func requestFamilyControlsAuthorization() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            familyControlsStatus = AuthorizationCenter.shared.authorizationStatus
            NudgeEngine.syncSchedulesAndShields(store: store)
        } catch {
            statusBannerMessage = "Bildschirmzeit-Freigabe fehlgeschlagen: \(error.localizedDescription)"
        }
    }

    func requestNotificationPermission() async {
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshNotificationStatus()
        } catch {
            statusBannerMessage = "Mitteilungen konnten nicht aktiviert werden."
        }
    }

    func refreshNotificationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationStatus = settings.authorizationStatus
    }

    // MARK: - Persistence Mutations

    func saveConfiguration(_ updated: AppConfiguration, bypassLock: Bool = false) {
        guard bypassLock || !isSettingsLocked else {
            showSettingsLockSheet = true
            return
        }
        config = updated
        store.saveConfiguration(updated)
        locationManager.syncMonitoredZones(updated.zones)
        NudgeEngine.syncSchedulesAndShields(store: store, resetLearningMonitors: true)
        reloadStateFromStore()
    }

    func upsertRule(_ rule: ScreenTimeRule) {
        var updated = config
        if let index = updated.rules.firstIndex(where: { $0.id == rule.id }) {
            updated.rules[index] = rule
        } else {
            updated.rules.append(rule)
        }
        saveConfiguration(updated)
    }

    func deleteRule(_ rule: ScreenTimeRule) {
        var updated = config
        updated.rules.removeAll { $0.id == rule.id }
        saveConfiguration(updated)
    }

    func upsertZone(_ zone: LocationZone) {
        var updated = config
        if let index = updated.zones.firstIndex(where: { $0.id == zone.id }) {
            updated.zones[index] = zone
        } else {
            updated.zones.append(zone)
        }
        saveConfiguration(updated)
    }

    func deleteZone(_ zone: LocationZone) {
        var updated = config
        updated.zones.removeAll { $0.id == zone.id }
        for idx in updated.rules.indices where updated.rules[idx].zoneID == zone.id {
            updated.rules[idx].zoneID = nil
        }
        if updated.sharedBudget.zoneID == zone.id {
            updated.sharedBudget.zoneID = nil
        }
        saveConfiguration(updated)
    }

    func upsertEarnRule(_ earnRule: EarnRule) {
        var updated = config
        if let index = updated.earnRules.firstIndex(where: { $0.id == earnRule.id }) {
            updated.earnRules[index] = earnRule
        } else {
            updated.earnRules.append(earnRule)
        }
        saveConfiguration(updated)
    }

    func deleteEarnRule(_ earnRule: EarnRule) {
        var updated = config
        updated.earnRules.removeAll { $0.id == earnRule.id }
        saveConfiguration(updated)
    }

    func addNFCTag(_ tag: RegisteredNFCTag) {
        var updated = config
        updated.nfcTags.append(tag)
        saveConfiguration(updated)
    }

    func deleteNFCTag(_ tag: RegisteredNFCTag) {
        var updated = config
        updated.nfcTags.removeAll { $0.id == tag.id }
        saveConfiguration(updated)
    }

    func updateSharedBudget(_ budget: SharedBudgetConfig) {
        var updated = config
        updated.sharedBudget = budget
        saveConfiguration(updated)
    }

    func updateQRConfig(_ qr: QRUnlockConfig) {
        var updated = config
        updated.qrConfig = qr
        saveConfiguration(updated)
    }

    // MARK: - Settings Lock-In

    func lockSettings(forHours hours: Int) {
        var updated = config
        updated.settingsLock.lockedUntil = Date().addingTimeInterval(Double(hours) * 3600)
        saveConfiguration(updated, bypassLock: true)
        store.mutateRuntimeState { state in
            state.appendEvent("Einstellungen für \(hours) Std. gesperrt")
        }
        reloadStateFromStore()
    }

    func startEmergencySettingsUnlock() {
        let challenge = NudgeChallengeGenerator.generateEmergencySettingsChallenge(
            length: config.settingsLock.emergencyCodeLength
        )
        activeChallenge = ActiveChallengeContext(
            target: nil,
            title: "Einstellungen entsperren",
            extensionMinutes: 0,
            challenge: challenge,
            learningAlternativeMinutes: nil,
            isTestMode: false,
            isEmergencySettingsUnlock: true
        )
    }

    // MARK: - Unlock Challenges & Deep Links

    func handleDeepLink(_ url: URL) {
        guard url.scheme == NudgeConstants.urlScheme else { return }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let targetStr = components.queryItems?.first(where: { $0.name == "target" })?.value,
           let target = UnlockTarget.from(queryValue: targetStr) {
            startUnlockChallenge(for: target)
        } else if let pending = runtimeState.pendingUnlockTarget {
            startUnlockChallenge(for: pending)
        }
    }

    func handleNotificationTarget(_ rawTarget: String?) {
        if let raw = rawTarget,
           let target = UnlockTarget.from(queryValue: raw) {
            startUnlockChallenge(for: target)
        } else if let pending = runtimeState.pendingUnlockTarget {
            startUnlockChallenge(for: pending)
        }
    }

    func startUnlockChallenge(for target: UnlockTarget) {
        reloadStateFromStore()
        switch target {
        case .rule(let ruleID):
            guard let rule = config.rules.first(where: { $0.id == ruleID }) else { return }
            guard rule.unlockPolicy.allowUnlock else {
                statusBannerMessage = "Für „\(rule.name)“ ist die Freischaltung deaktiviert."
                clearPendingTarget()
                return
            }
            let usedToday = runtimeState.extensionsUsedByRule[ruleID] ?? 0
            if let maxExt = rule.unlockPolicy.maxExtensionsPerDay, usedToday >= maxExt {
                statusBannerMessage = "Maximale Verlängerungen (\(maxExt)) für heute erreicht."
                clearPendingTarget()
                return
            }
            let challenge = NudgeChallengeGenerator.generate(
                policy: rule.unlockPolicy,
                extensionCountToday: usedToday,
                availableTags: config.nfcTags,
                qrConfig: config.qrConfig
            )
            let learningAlt: Int? = (rule.unlockPolicy.allowLearningApp && rule.unlockPolicy.hasLearningApps)
                ? rule.unlockPolicy.learningRequiredMinutes
                : nil
            activeChallenge = ActiveChallengeContext(
                target: target,
                title: rule.name,
                extensionMinutes: rule.unlockPolicy.extensionMinutes,
                challenge: challenge,
                learningAlternativeMinutes: learningAlt,
                isTestMode: false,
                isEmergencySettingsUnlock: false
            )

        case .sharedBudget:
            let policy = config.sharedBudget.unlockPolicy
            guard policy.allowUnlock else {
                statusBannerMessage = "Freischaltung fürs Tagesbudget ist deaktiviert."
                clearPendingTarget()
                return
            }
            let challenge = NudgeChallengeGenerator.generate(
                policy: policy,
                extensionCountToday: runtimeState.totalExtensionsToday,
                availableTags: config.nfcTags,
                qrConfig: config.qrConfig
            )
            activeChallenge = ActiveChallengeContext(
                target: .sharedBudget,
                title: "Gemeinsames Tagesbudget",
                extensionMinutes: policy.extensionMinutes,
                challenge: challenge,
                learningAlternativeMinutes: nil,
                isTestMode: false,
                isEmergencySettingsUnlock: false
            )
        }
    }

    func startTestChallenge(kind: ChallengeKind) {
        let policy = RuleUnlockPolicy(
            allowUnlock: true,
            extensionMinutes: 10,
            allowCode: true,
            allowEmojiCode: true,
            allowNFC: true,
            allowQR: true
        )
        let challenge = NudgeChallengeGenerator.generate(
            policy: policy,
            extensionCountToday: kind == .emojiCode ? 1 : (kind == .nfcTag || kind == .qrCode ? 2 : 0),
            availableTags: config.nfcTags,
            qrConfig: config.qrConfig,
            forcedKind: kind
        )
        activeChallenge = ActiveChallengeContext(
            target: nil,
            title: "Test-Hürde",
            extensionMinutes: 10,
            challenge: challenge,
            learningAlternativeMinutes: nil,
            isTestMode: true,
            isEmergencySettingsUnlock: false
        )
    }

    func completeActiveChallenge() {
        guard let context = activeChallenge else { return }
        activeChallenge = nil

        if context.isEmergencySettingsUnlock {
            var updated = config
            updated.settingsLock.lockedUntil = nil
            saveConfiguration(updated, bypassLock: true)
            store.mutateRuntimeState { state in
                state.appendEvent("Einstellungen per Notfall-Code entsperrt")
            }
            reloadStateFromStore()
            statusBannerMessage = "Einstellungen wurden entsperrt."
            return
        }

        if context.isTestMode {
            statusBannerMessage = "Test-Hürde erfolgreich gemeistert!"
            return
        }

        if let target = context.target {
            NudgeEngine.grantTemporaryUnlock(
                for: target,
                minutes: context.extensionMinutes,
                reason: "Hürde gemeistert",
                countAsExtension: true,
                store: store
            )
            reloadStateFromStore()
            statusBannerMessage = "+\(context.extensionMinutes) Min. freigeschaltet für \(context.title)."
        }
    }

    func cancelActiveChallenge() {
        activeChallenge = nil
        clearPendingTarget()
    }

    private func clearPendingTarget() {
        store.mutateRuntimeState { state in
            state.pendingUnlockTarget = nil
        }
        reloadStateFromStore()
    }
}
