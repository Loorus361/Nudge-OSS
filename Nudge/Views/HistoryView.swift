import SwiftUI
import NudgeCore

struct HistoryView: View {
    @Environment(AppState.self) private var app
    @State private var selectedKey: String?
    @State private var metric: Metric?

    private enum Metric: String, CaseIterable {
        case minutes = "Lernzeit", extensions = "Verlängert", limits = "Limits"

        func value(_ summary: DaySummary) -> Int? {
            switch self {
            case .extensions: summary.extensions
            case .minutes: summary.learnedMinutes
            case .limits: summary.limits
            }
        }
    }

    private var selectedMetric: Metric {
        metric ?? (days.contains { $0.learnedMinutes != nil } ? .minutes : .extensions)
    }
    private var dates: [Date] {
        let today = Calendar.current.startOfDay(for: .now)
        return (-6...0).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }
    private var days: [DaySummary] {
        (app.runtimeState.previousDays ?? []) + [DaySummary(app.runtimeState)]
    }
    private var selected: Date {
        dates.first { DailyRuntimeState.todayKey(for: $0) == selectedKey } ?? .now
    }
    private func summary(_ date: Date) -> DaySummary? {
        days.first { $0.dayKey == DailyRuntimeState.todayKey(for: date) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Die letzten 7 Tage").sectionTitle()
                        Picker("Anzeige", selection: Binding(get: { selectedMetric }, set: { metric = $0 })) {
                            ForEach(Metric.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(dates, id: \.self) { date in
                                column(date)
                            }
                        }
                        if selectedMetric == .minutes {
                            Text("Bestätigte Minuten aus deinen Lern-Apps. Ein Strich steht für fehlende Daten.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else if days.count < 7 {
                            Text("Ein Strich bedeutet, dass für den Tag keine Daten vorliegen.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }.paperCard()
                    Text(Calendar.current.isDateInToday(selected) ? "Heute" : selected.formatted(.dateTime.locale(Locale(identifier: "de_DE")).weekday(.wide).day().month(.wide)))
                        .sectionTitle()
                    if let day = summary(selected) {
                        VStack(spacing: 16) {
                            if let minutes = day.learnedMinutes {
                                HStack {
                                    Label("Gelernt", systemImage: "book.fill")
                                    Spacer()
                                    Text(minutes >= 15 ? "Mind. \(minutes) Min." : "\(minutes) Min.").bold()
                                }.foregroundStyle(Color.accentColor)
                                if day.usedLearningReset == true {
                                    Label("Tagesbonus eingelöst", systemImage: "gift.fill")
                                        .font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            stat("Verlängerungen", "key.fill", day.extensions)
                            stat("Lernhürden geschafft", "checkmark.circle.fill", day.goals)
                            stat("Limits erreicht", "hourglass", day.limits)
                        }.paperCard()
                    } else {
                        Text("Keine Aufzeichnung für diesen Tag.").foregroundStyle(.secondary).paperCard()
                    }
                    if Calendar.current.isDateInToday(selected), !app.runtimeState.recentEvents.isEmpty {
                        DisclosureGroup("Ereignisse heute") {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(app.runtimeState.recentEvents.enumerated()), id: \.offset) { _, event in
                                    Text(event).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }.font(.footnote).foregroundStyle(.secondary).padding(.top, 10)
                        }.paperCard()
                    }
                    Text("Nur auf diesem iPhone. Für frühere Tage bleiben nur die Summen erhalten.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 24)
            }.background(Color.canvas).navigationTitle("Verlauf")
        }
    }

    private func stat(_ label: String, _ symbol: String, _ number: Int) -> some View {
        HStack {
            Image(systemName: symbol).frame(width: 26).foregroundStyle(Color.accentColor)
            Text(label)
            Spacer()
            Text("\(number)").font(.headline.monospacedDigit())
        }
    }

    private func column(_ date: Date) -> some View {
        let amount = summary(date).flatMap(selectedMetric.value)
        let peak = max(1, days.compactMap(selectedMetric.value).max() ?? 1)
        let isSelected = Calendar.current.isDate(date, inSameDayAs: selected)
        let weekday = date.formatted(.dateTime.locale(Locale(identifier: "de_DE")).weekday(.abbreviated))
        return Button {
            selectedKey = DailyRuntimeState.todayKey(for: date)
        } label: {
            VStack(spacing: 8) {
                Text(amount.map(String.init) ?? "–").font(.caption.bold())
                ZStack(alignment: .bottom) {
                    Capsule().fill(Color.accentColor.opacity(0.08))
                    if let amount, amount > 0 {
                        Capsule().fill(isSelected ? Color.ember : Color.accentColor)
                            .frame(height: max(5, 95 * CGFloat(amount) / CGFloat(peak)))
                    }
                }.frame(width: 18, height: 95)
                Text(weekday.prefix(2)).font(.caption.weight(.semibold))
            }
            .foregroundStyle(isSelected ? Color.ember : .secondary)
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(isSelected ? Color.ember.opacity(0.10) : .clear, in: Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityLabel(weekday + ", " + (amount.map { "\($0) \(selectedMetric.rawValue)" } ?? "Keine Daten"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
