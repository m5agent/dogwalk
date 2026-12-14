import DogWalkCore
import SwiftUI
import WidgetKit

struct WatchComplicationEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetWalkSnapshot
}

struct WatchComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchComplicationEntry {
        WatchComplicationEntry(date: .now, snapshot: WidgetWalkSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchComplicationEntry) -> Void) {
        completion(WatchComplicationEntry(date: .now, snapshot: WidgetWalkSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchComplicationEntry>) -> Void) {
        let now = Date()
        let snap = WidgetWalkSnapshot.load()
        let cal = ChineseFormat.calendar
        var entries = [WatchComplicationEntry(date: now, snapshot: snap)]
        if let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            entries.append(WatchComplicationEntry(date: nextMidnight, snapshot: snap))
        }
        let next = cal.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct WatchComplicationView: View {
    let entry: WatchComplicationEntry
    @Environment(\.widgetFamily) private var family

    private var minutesToday: Int { entry.snapshot.effectiveTodayMinutes(at: entry.date) }
    private var goal: Int { max(1, entry.snapshot.dailyGoalMinutes) }
    private var progress: Double { min(1.0, Double(minutesToday) / Double(goal)) }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                Gauge(value: progress) {
                    Image(systemName: "pawprint.fill")
                } currentValueLabel: {
                    Text("\(minutesToday)")
                        .font(.caption2.bold().monospacedDigit())
                }
                .gaugeStyle(.accessoryCircular)
                .tint(.orange)
                .containerBackground(.clear, for: .widget)

            case .accessoryCorner:
                Image(systemName: "pawprint.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                    .widgetLabel {
                        Text("遛 \(minutesToday)/\(goal)分")
                    }
                    .containerBackground(.clear, for: .widget)

            case .accessoryInline:
                Label("\(entry.snapshot.dogName) · \(minutesToday)/\(goal)分", systemImage: "pawprint.fill")
                    .containerBackground(.clear, for: .widget)

            default:
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "pawprint.fill")
                            .foregroundStyle(.orange)
                        Text(entry.snapshot.dogName)
                            .font(.caption.bold())
                        Spacer()
                        Text("\(minutesToday)/\(goal)分")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: progress)
                        .tint(.orange)
                    if let poop = entry.snapshot.lastPoopDate {
                        HStack(spacing: 2) {
                            Text("上次便便：")
                            Text(poop, style: .relative)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    } else {
                        Text("点击抬腕开遛")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .containerBackground(.clear, for: .widget)
            }
        }
        .environment(\.locale, ChineseFormat.locale)
    }
}

@main
struct DogWalkWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DogWalkWatchComplication()
    }
}

struct DogWalkWatchComplication: Widget {
    let kind = "DogWalkWatchComplication"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WatchComplicationProvider()) { entry in
            WatchComplicationView(entry: entry)
        }
        .configurationDisplayName("带狗去")
        .description("表盘一瞥今日遛狗进度与上次便便时间。")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
