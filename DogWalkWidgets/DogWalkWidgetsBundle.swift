import ActivityKit
import AppIntents
import DogWalkCore
import SwiftUI
import WidgetKit

// MARK: - 控制中心专用轻量 Intent（无需主 App 复杂依赖，写入 App Group 队列或唤起主 App）

struct WidgetStartWalkControlIntent: AppIntent {
    static let title: LocalizedStringResource = "开始遛狗"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingWalkCommand.enqueue(PendingWalkCommand(action: .startWalk))
        return .result()
    }
}

struct WidgetLogPeeControlIntent: AppIntent {
    static let title: LocalizedStringResource = "快捷记尿尿"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingWalkCommand.enqueue(PendingWalkCommand(action: .logPee))
        return .result()
    }
}

struct WidgetLogPoopControlIntent: AppIntent {
    static let title: LocalizedStringResource = "快捷记便便"
    static let openAppWhenRun: Bool = true

    func perform() async throws -> some IntentResult {
        PendingWalkCommand.enqueue(PendingWalkCommand(action: .logPoop))
        return .result()
    }
}

// MARK: - 1. 桌面小组件（今日遛狗进度 + 上次便便距今）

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
        let entry = DogWalkTimelineEntry(date: .now, snapshot: WidgetWalkSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct DogWalkHomeWidgetView: View {
    let entry: DogWalkTimelineEntry
    @Environment(\.widgetFamily) private var family

    private var minutesToday: Int {
        entry.snapshot.todayActiveSeconds / 60
    }

    var body: some View {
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
                    Text("上次便便：\(ChineseFormat.elapsedSince(poop))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("今日 \(entry.snapshot.todayWalkCount) 次 · 暂无便便记录")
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
                Text("今日 \(entry.snapshot.todayWalkCount) 次")
                Spacer()
                if let poop = entry.snapshot.lastPoopDate {
                    Text("便 \(ChineseFormat.elapsedSince(poop))")
                } else {
                    Text("今日未记便")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)

            if family == .systemMedium {
                HStack(spacing: 8) {
                    Link(destination: URL(string: "dogwalk://start")!) {
                        Label("开始遛狗", systemImage: "figure.walk")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color(red: 0.12, green: 0.61, blue: 0.39), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.white)
                    }
                    Link(destination: URL(string: "dogwalk://pee")!) {
                        Label("尿尿", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.blue)
                    }
                    Link(destination: URL(string: "dogwalk://poop")!) {
                        Label("便便", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.brown.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(.brown)
                    }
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

// MARK: - 2. 锁屏实时活动与灵动岛（Live Activity）

struct DogWalkLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DogWalkActivityAttributes.self) { context in
            // 锁屏横幅
            VStack(spacing: 10) {
                HStack {
                    Label("\(context.attributes.dogName) · \(context.state.sourceLabel)", systemImage: "pawprint.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if context.state.isOverPuppyCap {
                        Text("已达幼犬上限")
                            .font(.caption2.bold())
                            .foregroundStyle(.red)
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(ChineseFormat.clockTimer(TimeInterval(context.state.elapsedSeconds)))
                        .font(.title.bold().monospacedDigit())
                    Spacer()
                    Text(ChineseFormat.distance(context.state.distanceMeters))
                        .font(.headline.monospacedDigit())
                    Text("· 尿\(context.state.peeCount) 便\(context.state.poopCount)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 10) {
                    Link(destination: URL(string: "dogwalk://pee")!) {
                        Label("记尿尿", systemImage: "drop.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color.blue.opacity(0.18), in: Capsule())
                            .foregroundStyle(.blue)
                    }
                    Link(destination: URL(string: "dogwalk://poop")!) {
                        Label("记便便", systemImage: "leaf.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Color.brown.opacity(0.22), in: Capsule())
                            .foregroundStyle(.brown)
                    }
                }
            }
            .padding(14)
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
                        Text(ChineseFormat.clockTimer(TimeInterval(context.state.elapsedSeconds)))
                            .font(.title2.bold().monospacedDigit())
                        Spacer()
                        Link(destination: URL(string: "dogwalk://pee")!) {
                            Label("尿 \(context.state.peeCount)", systemImage: "drop.fill")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.blue.opacity(0.25), in: Capsule())
                        }
                        Link(destination: URL(string: "dogwalk://poop")!) {
                            Label("便 \(context.state.poopCount)", systemImage: "leaf.fill")
                                .font(.caption2.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(.brown.opacity(0.30), in: Capsule())
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "pawprint.fill")
                    .foregroundStyle(context.state.isOverPuppyCap ? .red : .orange)
            } compactTrailing: {
                Text(ChineseFormat.clockTimer(TimeInterval(context.state.elapsedSeconds)))
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "pawprint.fill")
                    .foregroundStyle(.orange)
            }
        }
    }
}

// MARK: - 3. iOS 控制中心与锁屏一键控件（ControlWidget）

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
        .description("快速记录狗狗尿尿（遛狗中或在家均可）。")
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
        .description("快速记录狗狗便便。")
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
