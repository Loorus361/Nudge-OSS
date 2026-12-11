import SwiftUI
import WidgetKit
import ActivityKit
import NudgeCore

@main
struct NudgeLiveWidget: Widget {
    private let mint = Color(red: 0.53, green: 0.87, blue: 0.81)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NudgeTimeAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(context.state.name, systemImage: "hourglass")
                        .font(.headline).lineLimit(1).privacySensitive()
                    Spacer()
                    Text(value(context)).bold().monospacedDigit()
                }
                bar(context)
                detail(context)
            }
            .foregroundStyle(.white).padding(18)
            .activityBackgroundTint(Color(red: 0.06, green: 0.17, blue: 0.19))
            .activitySystemActionForegroundColor(mint)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.state.name, systemImage: "hourglass")
                        .font(.headline).lineLimit(1).privacySensitive()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(value(context)).font(.headline.monospacedDigit()).foregroundStyle(mint)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) { bar(context); detail(context) }
                        .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "hourglass").foregroundStyle(mint)
            } compactTrailing: {
                Text(context.isStale ? "–" : "≈\(context.state.estimate.remaining)m")
                    .font(.caption.bold().monospacedDigit()).foregroundStyle(mint)
            } minimal: {
                Text(context.isStale ? "–" : "\(context.state.estimate.remaining)")
                    .font(.caption2.bold().monospacedDigit()).foregroundStyle(mint)
            }.keylineTint(mint)
        }
    }

    private func value(_ context: ActivityViewContext<NudgeTimeAttributes>) -> String {
        context.isStale ? "Stand prüfen" : "≈ \(context.state.estimate.remaining) Min."
    }

    private func bar(_ context: ActivityViewContext<NudgeTimeAttributes>) -> some View {
        let estimate = context.state.estimate
        return ProgressView(value: Double(estimate.remaining), total: Double(estimate.total))
            .tint(mint).opacity(context.isStale ? 0.35 : 1)
    }

    private func detail(_ context: ActivityViewContext<NudgeTimeAttributes>) -> some View {
        let estimate = context.state.estimate
        let label = estimate.isShared ? "Tagesbudget" : estimate.isBonus ? "Bonuszeit" : "Restzeit"
        return Text("\(label) · Stand \(context.state.updated, style: .time) Uhr")
            .font(.caption).foregroundStyle(.white.opacity(0.8))
    }
}
