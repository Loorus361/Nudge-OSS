import SwiftUI
import FamilyControls
import DeviceActivity
import NudgeCore

struct TodayView: View {
    @Environment(AppState.self) private var appState
    @State private var showRecentEvents = false

    private var needsAnyPermission: Bool {
        appState.familyControlsStatus != .approved
            || !appState.locationManager.isAlwaysAuthorized
            || appState.notificationStatus != .authorized
    }

    private var activeZones: [LocationZone] {
        appState.config.zones.filter { appState.runtimeState.activeZoneIDs.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                if needsAnyPermission {
                    permissionsSection
                }

                locationAndLockSection

                activeRulesSection

                if appState.config.sharedBudget.isEnabled {
                    sharedBudgetSection
                }

                if !appState.runtimeState.recentEvents.isEmpty {
                    eventsSection
                }
            }
            .navigationTitle("Nudge")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.locationManager.requestOneTimeLocation()
                        appState.onAppBecomeActive()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Aktualisieren")
                }
            }
        }
    }

    // MARK: - Permissions Card

    private var permissionsSection: some View {
        Section {
            if appState.familyControlsStatus != .approved {
                permissionRow(
                    icon: "hourglass.badge.plus",
                    color: .accentColor,
                    title: "Bildschirmzeit erlauben",
                    subtitle: "Wird benötigt, um Apps & Websites zu pausieren.",
                    buttonTitle: "Erlauben"
                ) {
                    Task { await appState.requestFamilyControlsAuthorization() }
                }
            }

            if !appState.locationManager.isAlwaysAuthorized {
                permissionRow(
                    icon: "location.fill",
                    color: .blue,
                    title: appState.locationManager.isAtLeastWhenInUse
                        ? "Standort auf „Immer“ stellen"
                        : "Standort erlauben",
                    subtitle: "Damit Zuhause/Arbeit automatisch im Hintergrund erkannt werden.",
                    buttonTitle: appState.locationManager.isAtLeastWhenInUse ? "Einstellungen" : "Erlauben"
                ) {
                    if appState.locationManager.isAtLeastWhenInUse {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } else {
                        appState.locationManager.requestWhenInUseThenAlways()
                    }
                }
            }

            if appState.notificationStatus != .authorized {
                permissionRow(
                    icon: "bell.badge.fill",
                    color: .orange,
                    title: "Mitteilungen erlauben",
                    subtitle: "Für 5-Min.-Vorwarnungen & den Sprung vom Sperrbildschirm zur Hürde.",
                    buttonTitle: "Erlauben"
                ) {
                    Task { await appState.requestNotificationPermission() }
                }
            }
        } header: {
            Text("Einmalige Freigaben")
        }
    }

    private func permissionRow(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        buttonTitle: String,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }

            Spacer()

            Button(buttonTitle, action: action)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Location & Settings Lock

    private var locationAndLockSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: activeZones.isEmpty ? "figure.walk" : (activeZones.first?.symbol ?? "mappin.circle.fill"))
                    .font(.title2)
                    .foregroundStyle(activeZones.isEmpty ? .secondary : Color.accentColor)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(activeZones.isEmpty ? "Unterwegs" : activeZones.map(\.name).joined(separator: ", "))
                        .font(.headline)
                    Text(activeZones.isEmpty
                         ? (appState.config.zones.isEmpty
                            ? "Noch keine Orte angelegt (Tab „Hürden & Orte“)"
                            : "Aktuell in keiner gespeicherten Zone")
                         : "Standort-Regeln für diesen Ort sind aktiv")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)

            Button {
                appState.showSettingsLockSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: appState.isSettingsLocked ? "lock.shield.fill" : "lock.open.fill")
                        .font(.title3)
                        .foregroundStyle(appState.isSettingsLocked ? .green : .orange)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.isSettingsLocked ? "Einstellungen gesperrt" : "Einstellungen einloggen")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(appState.isSettingsLocked
                             ? "Noch \(appState.config.settingsLock.remainingDescription()) geschützt · Tippen für Notfall-Code"
                             : "Schütze deine Regeln für 12 Std. bis 7 Tage vor dir selbst")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        } header: {
            Text("Aktueller Status")
        }
    }

    // MARK: - Active Rules

    private var activeRulesSection: some View {
        Section {
            if appState.config.rules.isEmpty {
                ContentUnavailableView(
                    "Noch keine Regeln",
                    systemImage: "hourglass",
                    description: Text("Lege im Tab „Regeln“ deine erste Regel an – z. B. YouTube & X zuhause auf 30 Min. begrenzen.")
                )
            } else {
                ForEach(appState.config.rules.filter(\.isEnabled)) { rule in
                    ruleStatusRow(rule)
                }
            }
        } header: {
            Text("Regeln heute")
        }
    }

    private func ruleStatusRow(_ rule: ScreenTimeRule) -> some View {
        let inScope = NudgeEngine.isRuleInScope(rule, activeZoneIDs: appState.runtimeState.activeZoneIDs)
        let shielded = NudgeEngine.isRuleCurrentlyShielded(
            rule,
            config: appState.config,
            state: appState.runtimeState
        )
        let unlocked = appState.runtimeState.isRuleTemporarilyUnlocked(rule.id)
        let extensionsToday = appState.runtimeState.extensionsUsedByRule[rule.id] ?? 0
        let zoneName = appState.config.zones.first(where: { $0.id == rule.zoneID })?.name

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rule.name)
                        .font(.headline)
                    HStack(spacing: 6) {
                        if let zoneName {
                            Label(zoneName, systemImage: "mappin")
                        } else {
                            Label("Überall", systemImage: "globe")
                        }
                        if rule.timeWindow.enabled {
                            Text("· \(rule.timeWindow.formattedRange)")
                        }
                        Text("· \(rule.dailyLimitMinutes == 0 ? "Sofort gesperrt" : "\(rule.dailyLimitMinutes) Min.")")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                statusBadge(inScope: inScope, shielded: shielded, unlocked: unlocked)
            }

            if extensionsToday > 0 {
                Text("Heute bereits \(extensionsToday)x verlängert")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            if rule.unlockPolicy.allowUnlock && rule.unlockPolicy.allowLearningApp && rule.unlockPolicy.hasLearningApps {
                Label(
                    "Lernzeit aktiv: \(rule.unlockPolicy.learningRequiredMinutes) Min. → +\(rule.unlockPolicy.extensionMinutes) Min.",
                    systemImage: "sparkles"
                )
                .font(.caption)
                .foregroundStyle(.teal)
            }

            if shielded && rule.unlockPolicy.allowUnlock {
                Button {
                    appState.startUnlockChallenge(for: .rule(rule.id))
                } label: {
                    Label("+\(rule.unlockPolicy.extensionMinutes) Min. über Hürde freischalten", systemImage: "key.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func statusBadge(inScope: Bool, shielded: Bool, unlocked: Bool) -> some View {
        if shielded {
            Text("Pausiert")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.red.opacity(0.15), in: Capsule())
                .foregroundStyle(.red)
        } else if unlocked {
            Text("Bonus aktiv")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.orange.opacity(0.15), in: Capsule())
                .foregroundStyle(.orange)
        } else if inScope {
            Text("Aktiv")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.green.opacity(0.15), in: Capsule())
                .foregroundStyle(.green)
        } else {
            Text("Inaktiv")
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.secondary.opacity(0.12), in: Capsule())
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Shared Budget

    private var sharedBudgetSection: some View {
        let budget = appState.config.sharedBudget
        let exceeded = appState.runtimeState.sharedBudgetLimitReached
        let unlocked = appState.runtimeState.isSharedBudgetTemporarilyUnlocked()

        return Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gesamtbudget: \(budget.dailyLimitMinutes) Min./Tag")
                            .font(.subheadline.weight(.semibold))
                        Text(exceeded
                             ? (unlocked ? "Verlängerung läuft gerade" : "Tagesbudget aufgebraucht")
                             : "Überwacht alle Regeln mit gemeinsamem Budget")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    statusBadge(inScope: true, shielded: exceeded && !unlocked, unlocked: unlocked)
                }

                if exceeded && !unlocked && budget.unlockPolicy.allowUnlock {
                    Button {
                        appState.startUnlockChallenge(for: .sharedBudget)
                    } label: {
                        Label("+\(budget.unlockPolicy.extensionMinutes) Min. über Hürde", systemImage: "key.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text("Gemeinsames Budget")
        }
    }

    // MARK: - Earn Rules

    private var earnRulesSection: some View {
        Section {
            ForEach(appState.config.earnRules.filter(\.isEnabled)) { earn in
                let earnedToday = appState.runtimeState.earnedCountByEarnRule[earn.id] ?? 0
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(earn.name)
                            .font(.subheadline.weight(.semibold))
                        Text("\(earn.requiredMinutes) Min. lernen → +\(earn.rewardMinutes) Min. Freischaltung")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if earnedToday > 0 {
                        Text("\(earnedToday)x")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.teal.opacity(0.15), in: Capsule())
                            .foregroundStyle(.teal)
                    }
                }
            }
        } header: {
            Text("Zeit verdienen")
        }
    }

    // MARK: - Recent Events

    private var eventsSection: some View {
        let activeMonitors = DeviceActivityCenter().activities.count
        return Section {
            DisclosureGroup("Letzte Ereignisse (\(appState.runtimeState.recentEvents.count))", isExpanded: $showRecentEvents) {
                Text("Aktive Bildschirmzeit-Monitore: \(activeMonitors)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                ForEach(appState.runtimeState.recentEvents, id: \.self) { line in
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
