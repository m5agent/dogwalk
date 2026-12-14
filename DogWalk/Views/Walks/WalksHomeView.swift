import Charts
import DogWalkCore
import SwiftData
import SwiftUI

struct WalksHomeView: View {
    @Binding var showActiveWalkSheet: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session
    @Environment(WeatherService.self) private var weather

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkEntity.startDate, order: .reverse) private var walks: [WalkEntity]
    @Query(sort: \WalkEventEntity.timestamp, order: .reverse) private var allEvents: [WalkEventEntity]

    @State private var showPoopPickerSheet = false
    @State private var showManualWalkSheet = false
    @State private var showAddDogSheet = false

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    private var activeDog: DogEntity? {
        dogs.first { $0.id == settings.selectedDogID } ?? dogs.first
    }

    private var guidance: ExerciseGuidance? {
        activeDog.map { ExerciseGoalEngine.guidance(for: $0.toDTO()) }
    }

    private var todayWalks: [WalkEntity] {
        let startOfDay = ChineseFormat.calendar.startOfDay(for: .now)
        return walks.filter { $0.startDate >= startOfDay }
    }

    private var todayActiveMinutes: Int {
        todayWalks.reduce(0) { $0 + $1.activeSeconds } / 60
    }

    private var todayStandaloneEvents: [WalkEventEntity] {
        let startOfDay = ChineseFormat.calendar.startOfDay(for: .now)
        return allEvents.filter { $0.walkID == nil && $0.timestamp >= startOfDay }
    }

    private var lastPoop: WalkEventEntity? {
        allEvents.first { $0.type == .poop }
    }

    private var lastPee: WalkEventEntity? {
        allEvents.first { $0.type == .pee }
    }

    private var weeklyReport: WalkAnalyticsReport {
        WalkAnalyticsEngine.buildReport(
            walks: walks.map { $0.toDTO() },
            events: allEvents.map { $0.toDTO() },
            dogID: activeDog?.id,
            period: .week
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let banner = session.statusBanner ?? session.lastWatchSyncMessage {
                        statusBannerView(banner)
                    }

                    // 声明式模块编排：完全由 settings.uiLayout.phoneHomeModules（用户或 Agent）决定顺序与显隐
                    ForEach(settings.uiLayout.phoneHomeModules.filter(\.enabled)) { module in
                        renderModule(module.kind)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("带狗去")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if dogs.count > 1 {
                        Menu {
                            ForEach(dogs) { dog in
                                Button {
                                    settings.selectedDogID = dog.id
                                    session.syncDogsCatalogToWatch()
                                    session.refreshWidgetSnapshot(context: context)
                                } label: {
                                    if dog.id == activeDog?.id {
                                        Label(dog.name, systemImage: "checkmark")
                                    } else {
                                        Text(dog.name)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(activeDog?.name ?? "狗狗")
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.down")
                                    .font(.caption2)
                            }
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink {
                        WalkStatsView()
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    NavigationLink {
                        ThemeAndLayoutSettingsView()
                    } label: {
                        Image(systemName: "paintpalette")
                    }
                    Button {
                        showManualWalkSheet = true
                    } label: {
                        Image(systemName: "plus.circle")
                    }
                }
            }
            .sheet(isPresented: $showPoopPickerSheet) {
                QuickPoopSheet { score, note in
                    session.logQuickEvent(type: .poop, stoolScore: score, dogID: activeDog?.id, note: note)
                }
            }
            .sheet(isPresented: $showManualWalkSheet) {
                ManualWalkEntrySheet(defaultDogID: activeDog?.id)
            }
            .sheet(isPresented: $showAddDogSheet) {
                DogEditorSheet(dog: nil)
            }
            .task {
                if settings.selectedDogID == nil, let first = dogs.first {
                    settings.selectedDogID = first.id
                }
                let coord = session.latestLocation.map { GeoCoordinate(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) }
                    ?? settings.homeCoordinate
                await weather.refreshIfNeeded(coordinate: coord, label: settings.homeLabel.isEmpty ? nil : settings.homeLabel)
            }
        }
    }

    // MARK: - 声明式模块渲染分发

    @ViewBuilder
    private func renderModule(_ kind: PhoneHomeModuleKind) -> some View {
        switch kind {
        case .greetingHeader:
            greetingBanner
        case .weatherPawTip:
            if settings.weatherTipEnabled {
                weatherPawTipCard
            }
        case .agentBriefing:
            if let briefing = settings.uiLayout.agentBriefing {
                agentBriefingCard(briefing)
            }
        case .todayProgressHero:
            todaySummaryCard
        case .quickActions:
            primaryActionSection
        case .standalonePotty:
            if !todayStandaloneEvents.isEmpty {
                standalonePottyCard
            }
        case .weeklyOverviewMini:
            weeklyMiniCard
        case .recentWalks:
            recentWalksSection
        }
    }

    // MARK: - 1. 温馨时段问候

    private var greetingBanner: some View {
        let headline: String
        let subtitle: String
        if let dog = activeDog {
            let auto = DogWalkThemePalette.defaultGreeting(dogName: dog.name)
            headline = auto.headline
            subtitle = settings.uiLayout.customGreeting ?? auto.subtitle
        } else {
            headline = "欢迎来到带狗去"
            subtitle = settings.uiLayout.customGreeting ?? "记录每一次散步轨迹、排泄与旅行日记"
        }
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accent)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(palette.secondaryText)
            }
            Spacer()
            Text(settings.uiLayout.theme.displayName)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(palette.innerChip, in: Capsule())
                .foregroundStyle(palette.secondaryText)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 2. 气象与地面烫爪微提示

    private var weatherPawTipCard: some View {
        Group {
            if let advice = weather.advice {
                let tint = pawRiskColor(advice.level)
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: advice.level.systemImage)
                        .font(.title3)
                        .foregroundStyle(tint)
                        .frame(width: 34, height: 34)
                        .background(tint.opacity(0.14), in: Circle())

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(advice.level.badgeTitle)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(tint.opacity(0.15), in: Capsule())
                                .foregroundStyle(tint)
                            Text(advice.headline)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        Text(advice.detail)
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .warmCard(palette, padding: 13)
            } else if settings.homeCoordinate == nil && session.latestLocation == nil {
                HStack(spacing: 10) {
                    Image(systemName: "sun.max")
                        .foregroundStyle(palette.secondaryAccent)
                    Text("在「设置 → 常住地」标一下家的位置，首页会自动显示出门气温与地面防烫爪提示。")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                    Spacer()
                }
                .warmCard(palette, padding: 12)
            }
        }
    }

    private func pawRiskColor(_ level: PawHeatRiskLevel) -> Color {
        switch level {
        case .hotDanger: .red
        case .warmCaution: .orange
        case .rainy: .blue
        case .cool: .teal
        case .comfortable: palette.accent
        }
    }

    // MARK: - 3. Agent 每日贴士卡（由用户的个人 Agent 动态推送并经确认）

    private func agentBriefingCard(_ briefing: AgentBriefingCardData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption.bold())
                    .foregroundStyle(palette.secondaryAccent)
                Text(briefing.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                if let badge = briefing.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(palette.secondaryAccent.opacity(0.15), in: Capsule())
                        .foregroundStyle(palette.secondaryAccent)
                }
                Spacer()
                Button {
                    settings.uiLayout.agentBriefing = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                }
            }
            Text(briefing.message)
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
            Text("来自 \(briefing.updatedBy) · \(ChineseFormat.dateTime(briefing.updatedAt))")
                .font(.caption2)
                .foregroundStyle(palette.secondaryText.opacity(0.75))
        }
        .warmCard(palette, padding: 14)
        .overlay(
            RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                .stroke(palette.secondaryAccent.opacity(0.35), lineWidth: 1.2)
        )
    }

    // MARK: - 4. 今日遛狗温馨圆环主卡（无档案时展示首启建档引导卡）

    @ViewBuilder
    private var todaySummaryCard: some View {
        if let dog = activeDog {
            dogProgressHeroCard(dog)
        } else {
            firstDogOnboardingCard
        }
    }

    private var firstDogOnboardingCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "pawprint.fill")
                        .font(.title2)
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("添加你的第一只狗狗")
                        .font(.headline)
                        .foregroundStyle(palette.primaryText)
                    Text("填写名字与生日，即可开启每日运动建议、幼犬保护与社会化进度。")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 10) {
                Button {
                    showAddDogSheet = true
                } label: {
                    Label("新建狗狗档案", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(palette.accent, in: Capsule())
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                Spacer()
                watchStatusBadge
            }
        }
        .warmCard(palette)
    }

    private func dogProgressHeroCard(_ dog: DogEntity) -> some View {
        let goal = max(1, guidance?.dailyGoalMinutes ?? 60)
        let progress = min(1.0, Double(todayActiveMinutes) / Double(goal))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                WarmRingGauge(
                    progress: progress,
                    primaryValue: "\(todayActiveMinutes)",
                    unitLabel: "/ \(goal) 分",
                    accent: palette.accent,
                    secondaryAccent: palette.secondaryAccent,
                    trackColor: palette.innerChip,
                    size: 92
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        DogAvatarCircle(dog: dog, size: 30)
                        Text(dog.name)
                            .font(.headline)
                            .foregroundStyle(palette.primaryText)
                        if let age = guidance?.age {
                            Text(age.displayText)
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.accent.opacity(0.14), in: Capsule())
                                .foregroundStyle(palette.accent)
                        }
                        Spacer(minLength: 0)
                    }

                    Text(guidance?.isPuppyProtectionMode == true
                         ? "幼犬保护 · 单次上限 \(guidance?.singleWalkCapMinutes ?? 10) 分钟"
                         : "每日建议遛狗时长 \(goal) 分钟")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    HStack(spacing: 8) {
                        Text("今日 \(todayWalks.count) 次")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primaryText)
                        watchStatusBadge
                    }
                }
            }

            Divider().overlay(palette.cardBorder)

            HStack(spacing: 10) {
                pottyStatusPill(
                    title: "上次便便",
                    value: lastPoop.map { ChineseFormat.elapsedSince($0.timestamp) } ?? "暂无记录",
                    subtitle: lastPoop?.stoolScore.flatMap { StoolScoreInfo.info(for: $0)?.label },
                    icon: "leaf.fill",
                    tint: .brown
                )
                pottyStatusPill(
                    title: "上次尿尿",
                    value: lastPee.map { ChineseFormat.elapsedSince($0.timestamp) } ?? "暂无记录",
                    subtitle: lastPee.map { ChineseFormat.timeOnly($0.timestamp) },
                    icon: "drop.fill",
                    tint: .blue
                )
            }
        }
        .warmCard(palette)
    }

    private var watchStatusBadge: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(session.isWatchReachable ? Color.green : (session.isWatchPaired ? Color.orange : palette.secondaryText.opacity(0.45)))
                .frame(width: 6, height: 6)
            Text(session.isWatchReachable ? "Watch 已连" : (session.isWatchPaired ? "Watch 配对" : "手机模式"))
                .font(.caption2.weight(.medium))
                .foregroundStyle(palette.secondaryText)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(palette.innerChip, in: Capsule())
    }

    private func pottyStatusPill(title: String, value: String, subtitle: String?, icon: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
                Text(value)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(1)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(palette.innerChip, in: RoundedRectangle(cornerRadius: max(10, palette.cardRadius - 8), style: .continuous))
    }

    // MARK: - 5. 主按钮与随手记

    private var primaryActionSection: some View {
        VStack(spacing: 10) {
            Button {
                if session.isRecording {
                    showActiveWalkSheet = true
                } else {
                    let dog = activeDog
                    session.startPhoneWalk(
                        dogIDs: dog.map { [$0.id] } ?? [],
                        dogName: dog?.name ?? "狗狗",
                        puppyCapMinutes: guidance?.singleWalkCapMinutes
                    )
                    showActiveWalkSheet = true
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: session.isRecording ? "record.circle" : "figure.walk")
                        .font(.headline)
                    Text(session.isRecording
                         ? "回到正在进行的遛狗"
                         : (activeDog.map { "带 \($0.name) 出门遛狗" } ?? "直接开始出门遛狗"))
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: [palette.accent, palette.accent.opacity(0.86)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                )
                .foregroundStyle(.white)
                .shadow(color: palette.accent.opacity(0.28), radius: 10, y: 5)
            }
            .buttonStyle(.plain)

            HStack(spacing: 10) {
                Button {
                    session.logQuickEvent(type: .pee, dogID: activeDog?.id)
                } label: {
                    Label("随手记尿尿", systemImage: "drop.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: max(12, palette.cardRadius - 6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(12, palette.cardRadius - 6), style: .continuous)
                                .stroke(palette.cardBorder, lineWidth: 1)
                        )
                        .foregroundStyle(.blue)
                }
                .buttonStyle(.plain)

                Button {
                    showPoopPickerSheet = true
                } label: {
                    Label("随手记便便", systemImage: "leaf.fill")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: max(12, palette.cardRadius - 6), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: max(12, palette.cardRadius - 6), style: .continuous)
                                .stroke(palette.cardBorder, lineWidth: 1)
                        )
                        .foregroundStyle(.brown)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 6. 今日在家/阳台独立记录

    private var standalonePottyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("今日在家 / 阳台记录（\(todayStandaloneEvents.count)）")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.secondaryText)
            ForEach(todayStandaloneEvents) { ev in
                HStack(spacing: 10) {
                    Image(systemName: ev.type.systemImage)
                        .foregroundStyle(ev.type == .pee ? .blue : .brown)
                        .frame(width: 24)
                    Text(ev.type.displayName)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.primaryText)
                    if let score = ev.stoolScore, let info = StoolScoreInfo.info(for: score) {
                        Text(info.label)
                            .font(.caption)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.brown.opacity(0.12), in: Capsule())
                    }
                    if let note = ev.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(ChineseFormat.timeOnly(ev.timestamp))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                }
                .padding(.vertical, 3)
            }
        }
        .warmCard(palette, padding: 14)
    }

    // MARK: - 7. 本周迷你趋势卡（点击直达周/月/狗完整统计页）

    private var weeklyMiniCard: some View {
        let maxMinutes = Double(max(weeklyReport.dailyBuckets.map(\.activeMinutes).max() ?? 0, 20))
        return NavigationLink {
            WalkStatsView()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.bar.fill")
                            .foregroundStyle(palette.accent)
                        Text("近 7 天遛狗节奏")
                            .foregroundStyle(palette.primaryText)
                    }
                    .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(weeklyReport.totalWalks) 次 · \(ChineseFormat.distance(weeklyReport.totalDistanceMeters))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.secondaryText)
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                }

                Chart(weeklyReport.dailyBuckets) { bucket in
                    BarMark(
                        x: .value("日", bucket.date, unit: .day),
                        y: .value("分钟", bucket.activeMinutes > 0 ? Double(bucket.activeMinutes) : maxMinutes * 0.14)
                    )
                    .foregroundStyle(bucket.activeMinutes > 0 ? palette.accent : palette.innerChip)
                    .cornerRadius(4)
                }
                .chartYScale(domain: 0...maxMinutes)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day)) { value in
                        AxisValueLabel {
                            if let d = value.as(Date.self) {
                                Text(ChineseFormat.shortMonthDay(d))
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.secondaryText)
                            }
                        }
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 68)
            }
            .warmCard(palette, padding: 14)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 8. 遛狗时间线

    private var recentWalksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("遛狗时间线")
                    .font(.headline)
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text("共 \(walks.count) 次")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            .padding(.top, 4)

            if walks.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "pawprint.fill")
                        .font(.largeTitle)
                        .foregroundStyle(palette.accent.opacity(0.45))
                    Text("还没有遛狗记录")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    Text("戴上 Apple Watch 或点上方「\(activeDog.map { "带 \($0.name) 出门遛狗" } ?? "直接开始出门遛狗")」，即可记录轨迹、时长与沿途排泄点。")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .padding(.horizontal, 18)
                .warmCard(palette, padding: 8)
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(walks) { walk in
                        NavigationLink {
                            WalkDetailView(walk: walk)
                        } label: {
                            WalkTimelineRow(
                                walk: walk,
                                events: allEvents.filter { $0.walkID == walk.id },
                                dogs: dogs,
                                palette: palette
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func statusBannerView(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(palette.accent)
            Text(text)
                .font(.footnote)
                .foregroundStyle(palette.primaryText)
            Spacer()
            Button {
                session.statusBanner = nil
                session.lastWatchSyncMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryText)
            }
        }
        .warmCard(palette, padding: 12)
    }
}

struct WalkTimelineRow: View {
    let walk: WalkEntity
    let events: [WalkEventEntity]
    let dogs: [DogEntity]
    let palette: DogWalkThemePalette

    private var dogNames: String {
        let names = dogs.filter { walk.dogIDs.contains($0.id) }.map(\.name)
        return names.isEmpty ? "未指定" : names.joined(separator: "、")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(walk.placeName?.isEmpty == false ? walk.placeName! : (walk.cityName ?? "户外遛狗"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    Text("\(ChineseFormat.dateTime(walk.startDate)) · \(dogNames) · \(walk.walkerName)")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                }
                Spacer()
                HStack(spacing: 6) {
                    if !walk.inlinePhotoDatas.isEmpty {
                        Image(systemName: "photo")
                            .font(.caption2)
                            .foregroundStyle(palette.secondaryAccent)
                    }
                    Text(walk.source.displayName)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.innerChip, in: Capsule())
                        .foregroundStyle(palette.secondaryText)
                }
            }

            HStack(spacing: 16) {
                Label(ChineseFormat.duration(TimeInterval(walk.activeSeconds)), systemImage: "clock")
                Label(ChineseFormat.distance(walk.distanceMeters), systemImage: "figure.walk")
                let peeCount = events.filter { $0.type == .pee }.count
                let poopCount = events.filter { $0.type == .poop }.count
                if peeCount > 0 {
                    Label("\(peeCount)", systemImage: "drop.fill")
                        .foregroundStyle(.blue)
                }
                if poopCount > 0 {
                    Label("\(poopCount)", systemImage: "leaf.fill")
                        .foregroundStyle(.brown)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText.opacity(0.6))
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(palette.secondaryText)
        }
        .warmCard(palette, padding: 14)
    }
}

struct DogAvatarCircle: View {
    let dog: DogEntity?
    let size: CGFloat

    var body: some View {
        Group {
            if let data = dog?.avatarData, let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.accentColor.opacity(0.16)
                    Image(systemName: "pawprint.fill")
                        .font(.system(size: size * 0.44))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct QuickPoopSheet: View {
    let onConfirm: (Int?, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selectedScore: Int? = 2
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("便便性状（1–7 分，可选）") {
                    ForEach(StoolScoreInfo.all, id: \.score) { item in
                        Button {
                            selectedScore = (selectedScore == item.score) ? nil : item.score
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.label)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    Text(item.summary)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedScore == item.score {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
                Section("备注（可选）") {
                    TextField("例如：草坪边、量正常", text: $note)
                }
            }
            .navigationTitle("记录便便")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onConfirm(selectedScore, note.isEmpty ? nil : note)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ManualWalkEntrySheet: View {
    let defaultDogID: UUID?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkerEntity.createdAt) private var walkers: [WalkerEntity]

    @State private var startDate = Date().addingTimeInterval(-900)
    @State private var durationMinutes = 15
    @State private var distanceKmText = "0.8"
    @State private var placeName = ""
    @State private var cityName = ""
    @State private var note = ""
    @State private var selectedDogIDs: Set<UUID> = []
    @State private var selectedWalkerID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("时间与时长") {
                    DatePicker("开始时间", selection: $startDate)
                    Stepper("时长：\(durationMinutes) 分钟", value: $durationMinutes, in: 1...300)
                    HStack {
                        Text("距离（公里）")
                        Spacer()
                        TextField("0.8", text: $distanceKmText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                    }
                }
                Section("地点与参与对象") {
                    TextField("地点名（如：小区草坪 / 滨海公园）", text: $placeName)
                    TextField("城市（可选，如：上海、深圳）", text: $cityName)
                    if !walkers.isEmpty {
                        Picker("遛狗人", selection: $selectedWalkerID) {
                            ForEach(walkers) { w in
                                Text(w.name).tag(Optional(w.id))
                            }
                        }
                    }
                    ForEach(dogs) { dog in
                        Button {
                            if selectedDogIDs.contains(dog.id) {
                                selectedDogIDs.remove(dog.id)
                            } else {
                                selectedDogIDs.insert(dog.id)
                            }
                        } label: {
                            HStack {
                                Text(dog.name).foregroundStyle(.primary)
                                Spacer()
                                if selectedDogIDs.contains(dog.id) {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
                Section("备注") {
                    TextField("记录这次出门的小事", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("补录遛狗")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let defaultDogID { selectedDogIDs = [defaultDogID] }
                selectedWalkerID = walkers.first(where: \.isMe)?.id ?? walkers.first?.id
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let distMeters = max(0, (Double(distanceKmText) ?? 0) * 1000)
                        let secs = durationMinutes * 60
                        let walker = walkers.first { $0.id == selectedWalkerID }
                        let entity = WalkEntity(
                            startDate: startDate,
                            endDate: startDate.addingTimeInterval(Double(secs)),
                            activeSeconds: secs,
                            distanceMeters: distMeters,
                            source: .phone,
                            walkerID: walker?.id,
                            walkerName: walker?.name ?? "我",
                            dogIDs: Array(selectedDogIDs),
                            placeName: placeName.isEmpty ? nil : placeName,
                            cityName: cityName.isEmpty ? nil : cityName,
                            note: note.isEmpty ? nil : note
                        )
                        context.insert(entity)
                        try? context.save()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
