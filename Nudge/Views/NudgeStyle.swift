import SwiftUI
import NudgeCore

extension Color {
    static let canvas = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ?
            UIColor(red: 0.045, green: 0.085, blue: 0.09, alpha: 1) :
            UIColor(red: 0.961, green: 0.965, blue: 0.95, alpha: 1)
    })
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ?
            UIColor(red: 0.092, green: 0.145, blue: 0.15, alpha: 1) : .white
    })
    static let ember = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ?
            UIColor(red: 1, green: 0.71, blue: 0.46, alpha: 1) :
            UIColor(red: 0.65, green: 0.29, blue: 0.08, alpha: 1)
    })
    static let lagoon = Color(red: 0.085, green: 0.203, blue: 0.22)
}

extension View {
    func paperCard(_ inset: CGFloat = 17) -> some View {
        self.padding(inset)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.paper, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .shadow(color: .black.opacity(0.035), radius: 8, y: 3)
    }

    func nudgeForm() -> some View {
        self.scrollContentBackground(.hidden).background(Color.canvas)
    }

    func sectionTitle() -> some View {
        self.font(.title3.bold()).fontDesign(.rounded).padding(.leading, 3)
    }
}

struct SymbolTile: View {
    let name: String
    var tint: Color = .accentColor

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 19, weight: .semibold))
            .frame(width: 44, height: 44)
            .foregroundStyle(tint)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 15))
            .accessibilityHidden(true)
    }
}

struct ActionRow: View {
    let icon: String
    let title: String
    let detail: String
    var tint: Color = .accentColor

    var body: some View {
        HStack(spacing: 13) {
            SymbolTile(name: icon, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.leading)
        .contentShape(Rectangle())
    }
}

struct PebbleBanner<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var type
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, type.isAccessibilitySize ? 0 : 108)
            .padding(22)
            .frame(minHeight: 160, alignment: .leading)
            .foregroundStyle(.white)
            .background(alignment: .trailing) {
                if !type.isAccessibilitySize {
                    Image("Pebble").resizable().scaledToFit()
                        .frame(width: 186, height: 186)
                        .mask(RadialGradient(colors: [.white, .white, .clear],
                                             center: .center, startRadius: 44, endRadius: 93))
                        .offset(x: 24).accessibilityHidden(true)
                }
            }
            .background(LinearGradient(colors: [.lagoon, Color(red: 0.125, green: 0.30, blue: 0.32)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
    }
}

struct ProtectionButton: View {
    @Environment(AppState.self) private var app
    var body: some View {
        Button {
            app.protectionSheet = .all
        } label: {
            Image(systemName: app.isSettingsLocked ? "lock.fill" : "lock.open")
        }
        .accessibilityLabel(app.isSettingsLocked ? "Einstellungen entsperren" : "Einstellungen schützen")
    }
}

extension ScreenTimeRule {
    var limitLabel: String {
        if weeklyPlan != nil {
            guard let current = period() else { return "Zurzeit frei" }
            return current.limit == 0 ? "Sofort sperren" : "\(current.limit) Min. im Zeitraum"
        }
        return dailyLimitMinutes == 0 ? "Sofort sperren" : "\(dailyLimitMinutes) Min. pro Tag"
    }
    var symbol: String {
        if weeklyPlan != nil { return "calendar" }
        if dailyLimitMinutes == 0 { return timeWindow.enabled ? "moon.stars.fill" : "hand.raised.fill" }
        return unlockPolicy.allowUnlock && unlockPolicy.allowLearningApp ? "book.fill" : "hourglass"
    }
    func schedule(in config: AppConfiguration) -> String {
        let zone = config.zones.first { $0.id == zoneID }?.name ?? "Überall"
        return "\(zone) · \(weeklyPlan != nil ? period()?.window.formattedRange ?? "Wochenplan" : timeWindow.formattedRange)"
    }
}

enum RuleTemplate: String, CaseIterable, Identifiable {
    case daily = "Social Media"
    case night = "Nachtruhe"
    case learning = "Lernpause"
    case focus = "Fokuszeit"

    var id: String { rawValue }
    var details: String {
        switch self {
        case .daily: "30 Min. am Tag, dann eine Hürde"
        case .night: "Von 22 bis 7 Uhr konsequent sperren"
        case .learning: "10 Min. lernen für 15 Min. freie Zeit"
        case .focus: "Von 9 bis 12 Uhr ohne Ablenkung"
        }
    }
    var icon: String {
        switch self {
        case .daily: "hourglass"
        case .night: "moon.stars.fill"
        case .learning: "book.fill"
        case .focus: "scope"
        }
    }
    func draft() -> ScreenTimeRule {
        var rule = ScreenTimeRule(name: rawValue)
        if self != .daily {
            rule.dailyLimitMinutes = 0
            rule.warningBeforeMinutes = 0
            rule.includeInSharedBudget = false
            rule.unlockPolicy.allowUnlock = self == .learning
        }
        switch self {
        case .daily: break
        case .night, .focus:
            rule.timeWindow = TimeWindow(enabled: true, startHour: self == .night ? 22 : 9,
                                         endHour: self == .night ? 7 : 12, endMinute: 0)
        case .learning:
            rule.unlockPolicy = RuleUnlockPolicy(extensionMinutes: 15, allowCode: false,
                                                 allowEmojiCode: false, allowNFC: false, allowQR: false,
                                                 allowLearningApp: true)
        }
        return rule
    }
}

struct TemplateList: View {
    var select: (ScreenTimeRule) -> Void
    var body: some View {
        VStack(spacing: 0) {
            ForEach(RuleTemplate.allCases) { template in
                if template != .daily { Divider().padding(.leading, 57) }
                Button { select(template.draft()) } label: {
                    ActionRow(icon: template.icon, title: template.rawValue, detail: template.details,
                              tint: template == .daily ? .ember : .accentColor)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).paperCard(0)
    }
}

extension WeekPeriod {
    var summary: String {
        let amount = limit == 0 ? "Sofort sperren" : "\(limit) Min."
        return window.formattedRange + " · " + amount + (strict ? " · Strikt" : "")
    }
}
