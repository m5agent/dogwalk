import ActivityKit
import AppIntents
import DogWalkCore
import SwiftUI
import WidgetKit

// MARK: - 1. 桌面与锁屏小组件（支持跨午夜自动归零 + 原生相对时间 + 交互式免解锁打点）

struct DogWalkTimelineEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetWalkSnapshot
}

struct DogWalkTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> DogWalkTimelineEntry {
        DogWalkTimelineEntry(date: .now, snapshot: WidgetWalkSnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (DogWalkTimelineEntry) -> Void) {
        completion(DogWalkTimelineEntry(date: .now, snapshot: WidgetWalkSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DogWalkTimelineEntry>) -> Void) {
        let now = Date()
        let snap = WidgetWalkSnapshot.load()
        let cal = ChineseFormat.calendar
        var entries = [DogWalkTimelineEntry(date: now, snapshot: snap)]

        // 追加次日 00:00 的归零条目，确保午夜后未开 App 也不会继续显示昨日分钟数
        if let nextMidnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) {
            entries.append(DogWalkTimelineEntry(date: nextMidnight, snapshot: snap))
        }
        let nextRefresh = cal.date(byAdding: .minute, value: 30, to: now) ?? now.addingTimeInterval(1800)
        completion(Timeline(entries: entries, policy: .after(nextRefresh)))
    }
}

struct DogWalkHomeWidgetView: View {
    let entry: DogWalkTimelineEntry
    @Environment(\.widgetFamily) private var family

    private var minutesToday: Int {
        entry.snapshot.effectiveTodayMinutes(at: entry.date)
    }

    private var walksToday: Int {
        entry.snapshot.effectiveTodayWalkCount(at: entry.date)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                let goal = max(1, entry.snapshot.dailyGoalMinutes)
                let ratio = min(1.0, Double(minutesToday) / Double(goal))
                Gauge(value: ratio) {
                    Image(systemName: "pawprint.fill")
                } currentValueLabel: {
                    Text("\(minutesToday)")
                        .font(.caption2.bold().monospacedDigit())
                }
                .gaugeStyle(.accessoryCircular)
                .containerBackground(.clear, for: .widget)

            case .accessoryRectangular:
                let goal = max(1, entry.snapshot.dailyGoalMinutes)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Image(systemName: "pawprint.fill")
                        Text("\(entry.snapshot.dogName) · \(minutesToday)/\(goal)分")
                            .font(.caption.bold())
                    }
                    if let poop = entry.snapshot.lastPoopDate {
                        HStack(spacing: 3) {
                            Text("上次便便：")
                            Text(poop, style: .relative)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    } else {
                        Text("今日 \(walksToday) 次 · 暂无便便记录")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .containerBackground(.clear, for: .widget)

            case .accessoryInline:
                let goal = max(1, entry.snapshot.dailyGoalMinutes)
                Label("\(entry.snapshot.dogName) \(minutesToday)/\(goal)分", systemImage: "pawprint.fill")
                    .containerBackground(.clear, for: .widget)

            default:
                standardHomeCard
            }
        }
        .environment(\.locale, ChineseFormat.locale)
    }

    private var standardHomeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(entry.snapshot.dogName, systemImage: "pawprint.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color(red: 0.12, green: 0.61, blue: 0.39))
                Spacer()
                if entry.snapshot.isWalkingNow {
                    Text("遛狗中")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.2), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(minutesToday)")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("/ \(entry.snapshot.dailyGoalMinutes) 分")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: min(1.0, Double(minutesToday) / Double(max(1, entry.snapshot.dailyGoalMinutes))))
                .tint(Color(red: 0.12, green: 0.61, blue: 0.39))

            HStack {
                Text("今日 \(walksToday) 次")
                Spacer()
                if let poop = entry.snapshot.lastPoopDate {
                    HStack(spacing: 2) {
                        Text("便")
                        Text(poop, style: .relative)
                    }
                    .lineLimit(1)
                } else {
                    Text("今日未记便")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            if family == .systemMedium {
                HStack(spacing: 8) {
                    Button(intent: WidgetStartWalkControlIntent()) {
                        Label("开始遛狗", systemImage: "figure.walk")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.12, green: 0.61, blue: 0.39), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)

                    Button(intent: WidgetLogPeeControlIntent()) {
                        Label("尿尿", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)

                    Button(intent: WidgetLogPoopControlIntent()) {
                        Label("便便", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.brown.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.brown)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct DogWalkHomeWidget: Widget {
    let kind = "DogWalkHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DogWalkTimelineProvider()) { entry in
            DogWalkHomeWidgetView(entry: entry)
        }
        .configurationDisplayName("带狗去 · 今日遛狗")
        .description("支持桌面与锁屏：查看今日遛狗进度与距上次便便时间。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - 2. 锁屏实时活动与灵动岛（原生 timerInterval 零轮询走字 + 免解锁交互打点）

struct DogWalkLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DogWalkActivityAttributes.self) { context in
            VStack(spacing: 10) {
                HStack {
                    Label("\(context.attributes.dogName) · \(context.state.sourceLabel)", systemImage: "pawprint.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if context.state.isPaused {
                        Text("已暂停")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    } else if context.state.isOverPuppyCap {
                        Text("已达幼犬上限")
                            .font(.caption2.bold())
                            .foregroundStyle(.red)
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    liveTimerText(state: context.state)
                        .font(.title.bold().monospacedDigit())
                    Spacer()
                    Text(ChineseFormat.distance(context.state.distanceMeters))
                        .font(.headline.monospacedDigit())
                    Text("· 尿\(context.state.peeCount) 便\(context.state.poopCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Button(intent: WidgetLogPeeControlIntent()) {
                        Label("记尿尿", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color.blue.opacity(0.18), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)

                    Button(intent: WidgetLogPoopControlIntent()) {
                        Label("记便便", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color.brown.opacity(0.22), in: Capsule())
                            .foregroundStyle(.brown)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .environment(\.locale, ChineseFormat.locale)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.attributes.dogName, systemImage: "pawprint.fill")
                        .font(.caption.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ChineseFormat.distance(context.state.distanceMeters))
                        .font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        liveTimerText(state: context.state)
                            .font(.title2.bold().monospacedDigit())
                        Spacer()
                        Button(intent: WidgetLogPeeControlIntent()) {
                            Label("尿 \(context.state.peeCount)", systemImage: "drop.fill")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.blue.opacity(0.25), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button(intent: WidgetLogPoopControlIntent()) {
                            Label("便 \(context.state.poopCount)", systemImage: "leaf.fill")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.brown.opacity(0.30), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } compactLeading: {
                Image(systemName: "pawprint.fill")
                    .foregroundStyle(context.state.isOverPuppyCap ? .red : .orange)
            } compactTrailing: {
                liveTimerText(state: context.state)
                    .font(.caption2.monospacedDigit())
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "pawprint.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func liveTimerText(state: DogWalkActivityAttributes.ContentState) -> some View {
        if !state.isPaused, let ref = state.timerReferenceDate {
            Text(timerInterval: ref...Date.distantFuture, countsDown: false)
        } else {
            Text(ChineseFormat.clockTimer(TimeInterval(state.elapsedSeconds)))
        }
    }
}

// MARK: - 3. iOS 控制中心与锁屏一键控件（复用 DogWalkCore 双 Target 共享意图）

struct StartWalkControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yunxuanwu.dogwalk.control.start") {
            ControlWidgetButton(action: WidgetStartWalkControlIntent()) {
                Label("开始遛狗", systemImage: "figure.walk")
            }
        }
        .displayName("开始遛狗")
        .description("一键打开「带狗去」开始记录轨迹。")
    }
}

struct LogPeeControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yunxuanwu.dogwalk.control.pee") {
            ControlWidgetButton(action: WidgetLogPeeControlIntent()) {
                Label("记尿尿", systemImage: "drop.fill")
            }
        }
        .displayName("记一次尿尿")
        .description("无需解锁进入 App，快速记录狗狗尿尿。")
    }
}

struct LogPoopControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.yunxuanwu.dogwalk.control.poop") {
            ControlWidgetButton(action: WidgetLogPoopControlIntent()) {
                Label("记便便", systemImage: "leaf.fill")
            }
        }
        .displayName("记一次便便")
        .description("无需解锁进入 App，快速记录狗狗便便。")
    }
}

@main
struct DogWalkWidgetsBundle: WidgetBundle {
    var body: some Widget {
        DogWalkHomeWidget()
        DogWalkLiveActivityWidget()
        StartWalkControlWidget()
        LogPeeControlWidget()
        LogPoopControlWidget()
    }
}
