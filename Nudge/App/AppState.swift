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
    let isTestMode: Bool
    let emergencyScope: ProtectionScope?
    var periodKey: String?
    var isEmergencySettingsUnlock: Bool { emergencyScope != nil }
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
    var protectionSheet: ProtectionScope?
    private var pendingEmergencyScope: ProtectionScope?
    private var protectionClock = Date()
    var statusBannerMessage: String?
    var liveRuleID: UUID?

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
        config.settingsLock.isLocked(at: protectionClock)
    }

    func protection(for id: UUID) -> ProtectionScope? {
        config.protection(for: id, at: protectionClock)
    }

    var protectedRules: [ScreenTimeRule] {
        config.protectedRules(at: protectionClock)
    }

    func deadline(for scope: ProtectionScope) -> Date? {
        config.settingsLock.deadline(for: scope, at: protectionClock)
    }

    var qrProtection: ScreenTimeRule? {
        protectedRules.first { $0.unlockPolicy.allowUnlock && $0.unlockPolicy.allowQR }
    }

    func tagProtection(for id: UUID) -> ScreenTimeRule? {
        protectedRules.first { rule in
            let policy = rule.unlockPolicy
            return policy.allowUnlock && policy.allowNFC &&
                config.tags(for: rule, at: protectionClock).contains { $0.id == id }
        }
    }

    func toggleLiveTime(for rule: ScreenTimeRule) async {
        if NudgeLive.currentID == rule.id {
            await NudgeLive.stop(rule.id)
            liveRuleID = nil
            return
        }
        do {
            if try await NudgeLive.start(rule.id) {
                liveRuleID = rule.id
            } else {
                statusBannerMessage = "Für diese Regel läuft gerade kein Zeitlimit."
            }
        } catch {
            statusBannerMessage = "Live-Anzeige nicht verfügbar. Prüfe die Live-Aktivitäten in den iPhone-Einstellungen."
        }
    }

    func onAppBecomeActive() {
        liveRuleID = NudgeLive.currentID
        reloadStateFromStore()
        familyControlsStatus = AuthorizationCenter.shared.authorizationStatus
        locationManager.syncMonitoredZones(config.zones)
        Task {
            await refreshNotificationStatus()
        }
        NudgeEngine.syncSchedulesAndShields(store: store)

        runtimeState = store.loadRuntimeState()

        // If the user tapped "Freischalten" on a Shield overlay, jump straight into the challenge!
        if let target = activeChallenge?.target,
           !NudgeEngine.canStartChallenge(for: target, config: config, state: runtimeState) {
            activeChallenge = nil
        }
        if let pending = runtimeState.pendingUnlockTarget, activeChallenge == nil, protectionSheet == nil {
            startUnlockChallenge(for: pending)
        }
    }

    func refreshMinute() {
        liveRuleID = NudgeLive.currentID
        protectionClock = Date()
        let previous = runtimeState
        runtimeState = store.loadRuntimeState()
        if previous.dayKey != runtimeState.dayKey {
            NudgeEngine.syncSchedulesAndShields(store: store)
            reloadStateFromStore()
        } else if !previous.temporaryUnlockUntilByRule.isEmpty ||
            previous.sharedBudgetUnlockUntil != nil {
            NudgeEngine.recomputeAndApplyShields(store: store)
        }
    }

    func reloadStateFromStore() {
        protectionClock = Date()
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

    func saveConfiguration(_ updated: AppConfiguration) {
        if let scope = config.blockingProtection(for: updated) {
            protectionSheet = scope
            return
        }
        let changedGoals = updated.rules.filter { rule in
            guard let old = config.rules.first(where: { $0.id == rule.id }) else { return false }
            return old.unlockPolicy.learningRequiredMinutes != rule.unlockPolicy.learningRequiredMinutes
                || old.unlockPolicy.learningSelection != rule.unlockPolicy.learningSelection
        }.map(\.id)
        config = updated
        store.saveConfiguration(updated)
        locationManager.syncMonitoredZones(updated.zones)
        NudgeEngine.syncSchedulesAndShields(store: store, changedGoals: Set(changedGoals))
        reloadStateFromStore()
    }

    func useLearningCredit(for rule: ScreenTimeRule) {
        guard familyControlsStatus == .approved else { return }
        let granted = NudgeEngine.redeemLearningCredit(for: rule.id, store: store)
        reloadStateFromStore()
        if granted {
            if activeChallenge?.target == .rule(rule.id) { activeChallenge = nil }
            statusBannerMessage = "Lernbonus für \(rule.name) · +\(rule.learningReward) Min."
        } else {
            statusBannerMessage = "Der Lernbonus konnte gerade nicht gestartet werden."
        }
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

    func updateQRConfig(_ qr: QRUnlockConfig) {
        var updated = config
        updated.qrConfig = qr
        saveConfiguration(updated)
    }

    // MARK: - Settings Lock-In

    func protect(_ scope: ProtectionScope, until date: Date) {
        let now = Date()
        guard date > now, !config.settingsLock.isLocked(at: now),
              config.settingsLock.deadline(for: scope, at: now) == nil else { return }
        if case .rule(let id) = scope, !config.rules.contains(where: { $0.id == id }) { return }
        setProtection(scope, until: date)
    }

    // Only metadata changes. Do not restart ongoing learning and usage timers.
    private func setProtection(_ scope: ProtectionScope, until date: Date?) {
        let name: String
        switch scope {
        case .all: name = "Alle Einstellungen"
        case .rule(let id):
            guard let rule = config.rules.first(where: { $0.id == id }) else { return }
            name = "Regel „\(rule.name)“"
        }
        config.setProtection(scope, until: date)
        store.saveConfiguration(config)
        protectionClock = Date()
        let message = name + (date == nil ? " entsperrt" : " geschützt")
        runtimeState = store.mutateRuntimeState { $0.appendEvent(message) }
        statusBannerMessage = message
    }

    func requestEmergencyUnlock(_ scope: ProtectionScope) {
        pendingEmergencyScope = scope
        protectionSheet = nil
    }

    func protectionSheetDismissed() {
        guard let scope = pendingEmergencyScope else { return }
        pendingEmergencyScope = nil
        guard config.settingsLock.deadline(for: scope) != nil else { return }
        let title: String
        switch scope {
        case .all: title = "Einstellungen entsperren"
        case .rule(let id):
            guard !config.settingsLock.isLocked(), let rule = config.rules.first(where: { $0.id == id }) else { return }
            title = "„\(rule.name)“ entsperren"
        }
        activeChallenge = ActiveChallengeContext(
            target: nil,
            title: title,
            extensionMinutes: 0,
            challenge: NudgeChallengeGenerator.generateEmergencySettingsChallenge(
                length: config.settingsLock.emergencyCodeLength
            ),
            isTestMode: false,
            emergencyScope: scope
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
        guard activeChallenge == nil else { return }
        guard NudgeEngine.canStartChallenge(for: target, config: config, state: runtimeState) else {
            statusBannerMessage = "Für diese Sperre ist gerade keine Verlängerung verfügbar."
            clearPendingTarget()
            return
        }
        switch target {
        case .rule(let ruleID):
            guard let rule = config.rules.first(where: { $0.id == ruleID }) else { return }
            let offer = rule.offer(in: runtimeState)
            let challenge = NudgeChallengeGenerator.generate(
                policy: rule.unlockPolicy,
                extensionCountToday: offer.level,
                availableTags: config.tags(for: rule),
                qrConfig: config.qrConfig
            )
            activeChallenge = ActiveChallengeContext(
                target: target,
                title: rule.name,
                extensionMinutes: offer.minutes,
                challenge: challenge,
                isTestMode: false,
                emergencyScope: nil,
                periodKey: rule.periodKey(at: Date())
            )

        case .sharedBudget:
            let policy = config.sharedBudget.unlockPolicy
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
                isTestMode: false,
                emergencyScope: nil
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
            isTestMode: true,
            emergencyScope: nil
        )
    }

    func completeActiveChallenge() {
        guard let context = activeChallenge else { return }
        activeChallenge = nil

        if let scope = context.emergencyScope {
            guard scope == .all || !config.settingsLock.isLocked() else { return }
            setProtection(scope, until: nil)
            return
        }

        if context.isTestMode {
            statusBannerMessage = "Test-Hürde erfolgreich gemeistert!"
            return
        }

        if let target = context.target {
            reloadStateFromStore()
            if case .rule(let id) = target, context.periodKey != config.rules.first(where: { $0.id == id })?.periodKey(at: Date()) {
                statusBannerMessage = "Der Zeitraum hat sich geändert. Bitte öffne die Regel erneut."
                clearPendingTarget()
                return
            }
            guard NudgeEngine.canStartChallenge(for: target, config: config, state: runtimeState) else {
                statusBannerMessage = "Diese Sperre hat sich inzwischen geändert."
                clearPendingTarget()
                return
            }
            let granted = NudgeEngine.grantTemporaryUnlock(
                for: target,
                minutes: context.extensionMinutes,
                reason: "Hürde gemeistert",
                countAsExtension: true,
                store: store
            )
            reloadStateFromStore()
            statusBannerMessage = granted ? "+\(context.extensionMinutes) Min. freigeschaltet für \(context.title)." : "Freischaltung konnte nicht gestartet werden."
        }
    }

    func cancelActiveChallenge() {
        activeChallenge = nil
        clearPendingTarget()
    }

    func clearPendingTarget() {
        guard store.loadRuntimeState().pendingUnlockTarget != nil else { return }
        store.mutateRuntimeState { state in
            state.pendingUnlockTarget = nil
        }
        reloadStateFromStore()
    }
}
