import Charts
import DogWalkCore
import SwiftData
import SwiftUI

struct WalkStatsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AppSettingsStore.self) private var settings

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkEntity.startDate, order: .reverse) private var walks: [WalkEntity]
    @Query(sort: \WalkEventEntity.timestamp, order: .reverse) private var allEvents: [WalkEventEntity]

    @State private var period: StatsPeriod = .week
    @State private var filterDogID: UUID? = nil
    @State private var cachedReport: WalkAnalyticsReport = WalkAnalyticsEngine.buildReport(
        walks: [],
        events: [],
        dogID: nil,
        period: .week
    )

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    private var refreshKey: String {
        let latestWalk = walks.first?.updatedAt.timeIntervalSince1970 ?? 0
        let latestEvent = allEvents.first?.id.uuidString ?? "none"
        return "\(period.rawValue)-\(filterDogID?.uuidString ?? "all")-\(walks.count)-\(latestWalk)-\(allEvents.count)-\(latestEvent)-\(dogs.count)"
    }

    private var chartAxisStrideDays: Int {
        switch period {
        case .week: return 1
        case .month: return 6
        case .all: return 3
        }
    }

    var body: some View {
        let report = cachedReport
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    Picker("时间范围", selection: $period) {
                        ForEach(StatsPeriod.allCases) { p in
                            Text(p.rawValue).tag(p)
                        }
                    }
                    .pickerStyle(.segmented)

                    if dogs.count > 1 {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(title: "全部狗狗", selected: filterDogID == nil) { filterDogID = nil }
                                ForEach(dogs) { dog in
                                    filterChip(title: dog.name, selected: filterDogID == dog.id) { filterDogID = dog.id }
                                }
                            }
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    statTile("累计遛狗", "\(report.totalWalks) 次", detail: "覆盖 \(report.activeDaysCount) 个外出日", icon: "figure.walk")
                    statTile("总时长", ChineseFormat.duration(TimeInterval(report.totalActiveSeconds)), detail: "均次 \(report.averageWalkMinutes) 分钟", icon: "clock.fill")
                    statTile("累计里程", ChineseFormat.distance(report.totalDistanceMeters), detail: "单次最长 \(ChineseFormat.distance(report.longestWalkMeters))", icon: "map.fill")
                    statTile("排泄记录", "尿\(report.totalPees) · 便\(report.totalPoops)", detail: "含在家/阳台独立记录", icon: "leaf.fill")
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(period == .all ? "近 14 天每日遛狗时长（分钟）" : "每日遛狗时长（分钟）")
                            .font(.headline)
                            .foregroundStyle(palette.primaryText)
                        Spacer()
                        Text("无连胜焦虑，按自己的节奏走")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                    }

                    Chart(report.dailyBuckets) { bucket in
                        BarMark(
                            x: .value("日期", bucket.date, unit: .day),
                            y: .value("分钟", bucket.activeMinutes)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [palette.accent, palette.secondaryAccent],
                                startPoint: .bottom,
                                endPoint: .top
                            )
                        )
                        .cornerRadius(6)
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: chartAxisStrideDays)) { value in
                            AxisValueLabel {
                                if let d = value.as(Date.self) {
                                    Text(ChineseFormat.shortMonthDay(d))
                                        .font(.caption2)
                                }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            AxisGridLine()
                            AxisValueLabel {
                                if let m = value.as(Int.self) {
                                    Text("\(m)分").font(.caption2)
                                }
                            }
                        }
                    }
                    .frame(height: 190)
                }
                .warmCard(palette)

                VStack(alignment: .leading, spacing: 10) {
                    Text("便便性状分布（1–7 评分）")
                        .font(.headline)
                        .foregroundStyle(palette.primaryText)

                    if report.stoolDistribution.isEmpty {
                        Text("该时间段内暂无带性状评分的便便记录。")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    } else {
                        let maxCount = max(1, report.stoolDistribution.map(\.count).max() ?? 1)
                        ForEach(report.stoolDistribution) { item in
                            HStack(spacing: 10) {
                                Text(item.label)
                                    .font(.caption)
                                    .frame(width: 96, alignment: .leading)
                                    .foregroundStyle(palette.primaryText)
                                GeometryReader { geo in
                                    RoundedRectangle(cornerRadius: 5)
                                        .fill(item.score == 2 || item.score == 3 ? palette.accent : (item.score >= 5 ? Color.orange : Color.brown))
                                        .frame(width: max(12, geo.size.width * CGFloat(item.count) / CGFloat(maxCount)))
                                }
                                .frame(height: 12)
                                Text("\(item.count) 次")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(palette.secondaryText)
                                    .frame(width: 36, alignment: .trailing)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(item.label)：\(item.count) 次")
                        }
                    }
                }
                .warmCard(palette)
            }
            .padding(16)
        }
        .background(palette.canvas.ignoresSafeArea())
        .navigationTitle("统计与里程碑")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: refreshKey) {
            cachedReport = WalkAnalyticsEngine.buildReport(
                walks: walks.map { $0.toSummaryDTO() },
                events: allEvents.map { $0.toDTO() },
                dogID: filterDogID,
                period: period,
                includeUnassignedWhenFilteringDog: dogs.count <= 1
            )
        }
    }

    private func filterChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? palette.accent : palette.card, in: Capsule())
                .foregroundStyle(selected ? palette.onAccent : palette.primaryText)
                .overlay(Capsule().stroke(palette.cardBorder, lineWidth: selected ? 0 : 1))
        }
        .buttonStyle(.plain)
    }

    private func statTile(_ title: String, _ value: String, detail: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
            Text(value)
                .font(.title3.bold().monospacedDigit())
                .foregroundStyle(palette.primaryText)
                .minimumScaleFactor(0.75)
                .lineLimit(1)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(palette.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .warmCard(palette, padding: 14)
    }
}
