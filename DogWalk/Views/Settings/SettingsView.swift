import AppIntents
import DogWalkCore
import HealthKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Binding var pendingImportPreview: ImportPreviewSummary?

    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session
    @Environment(HealthKitManager.self) private var health
    @Environment(AgentExportService.self) private var agentSync

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkerEntity.createdAt) private var walkers: [WalkerEntity]

    @State private var showImportFilePicker = false
    @State private var showAgentFolderPicker = false
    @State private var showHealthKitImport = false
    @State private var showHealthKitDisclosure = false
    @State private var showAddWalkerAlert = false
    @State private var newWalkerName = ""
    @State private var backupURL: URL?
    @State private var infoMessage: String?

    var body: some View {
        @Bindable var bindSettings = settings

        NavigationStack {
            Form {
                // 0. 主题风格与界面编排（同时支持 Agent 驱动布局）
                Section {
                    NavigationLink {
                        ThemeAndLayoutSettingsView()
                    } label: {
                        HStack {
                            Label("主题风格与手机/手表界面编排", systemImage: "paintpalette.fill")
                            Spacer()
                            Text(settings.uiLayout.theme.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("外观与个性化")
                } footer: {
                    Text("内置 4 套温馨/户外主题，可自定义 iPhone 首页模块与 Apple Watch 打点按钮，也可授权你的 Agent 提议布局。")
                }

                // 1. Apple Watch 与快捷指令体系
                Section("Apple Watch 与一键触发") {
                    LabeledContent("Apple Watch") {
                        Text(session.isWatchReachable ? "已连接可用" : (session.isWatchPaired ? "已配对（离线可独立录）" : "未检测到配对"))
                            .foregroundStyle(session.isWatchReachable ? .green : .secondary)
                    }
                    NavigationLink {
                        ShortcutsGuideView()
                    } label: {
                        Label("快捷指令、操作按钮与 NFC 自动化", systemImage: "bolt.fill")
                    }
                }

                // 2. Apple 健康（HealthKit）显式披露（Guideline 2.5.1）
                Section("Apple 健康（HealthKit）") {
                    Button {
                        Task {
                            let ok = await health.requestAuthorization()
                            infoMessage = ok ? "Apple 健康授权窗口已完成。" : (health.lastError ?? "授权未完成。")
                        }
                    } label: {
                        Label("授权读写 Apple 健康数据", systemImage: "heart.text.square")
                    }

                    Picker("写入训练类型（护 VO2 Max）", selection: $bindSettings.hkWriteMode) {
                        ForEach(HealthKitWorkoutWriteMode.allCases) { mode in
                            Text(mode.shortName).tag(mode)
                        }
                    }
                    Text(settings.hkWriteMode.explanation)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        showHealthKitImport = true
                    } label: {
                        Label("从 Apple 健康补录历史步行", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        showHealthKitDisclosure = true
                    } label: {
                        Label("Apple 健康数据说明与隐私边界", systemImage: "info.circle")
                    }
                }

                // 3. 常住地与提醒
                Section("常住地（用于旅行自动发现与隐私区）") {
                    if let _ = settings.homeCoordinate {
                        LabeledContent("常住地", value: settings.homeLabel.isEmpty ? "已设定坐标" : settings.homeLabel)
                        Button("更新为当前位置") {
                            captureHomeLocation()
                        }
                        Button("清除常住地", role: .destructive) {
                            settings.clearHome()
                        }
                    } else {
                        Button {
                            captureHomeLocation()
                        } label: {
                            Label("将当前位置设为家", systemImage: "house.fill")
                        }
                    }
                    Stepper("旅行自动建议阈值：\(Int(settings.tripDistanceThresholdKm)) 公里",
                            value: $bindSettings.tripDistanceThresholdKm,
                            in: 5...200,
                            step: 5)
                }

                Section("本地提醒与安全兜底") {
                    Toggle("出门气温与地面防烫爪提示", isOn: $bindSettings.weatherTipEnabled)
                    Toggle("到家 / 静止忘关遛狗提醒", isOn: $bindSettings.autoEndGuardEnabled)
                    Toggle("幼犬单次时长上限提醒", isOn: $bindSettings.puppyCapAlertEnabled)
                    Toggle("每日未遛狗提醒", isOn: $bindSettings.unwalkedReminderEnabled)
                    if settings.unwalkedReminderEnabled {
                        Stepper("提醒时刻：\(String(format: "%02d:%02d", settings.unwalkedReminderHour, settings.unwalkedReminderMinute))",
                                value: $bindSettings.unwalkedReminderHour,
                                in: 7...23)
                    }
                    Toggle("距上次便便过久提醒", isOn: $bindSettings.poopOverdueReminderEnabled)
                    if settings.poopOverdueReminderEnabled {
                        Stepper("超过 \(settings.poopOverdueHours) 小时提醒", value: $bindSettings.poopOverdueHours, in: 6...36)
                    }
                }

                // 4. 多人遛狗与备份导入导出
                Section("多人遛狗与数据迁移") {
                    NavigationLink {
                        WalkersManagerView(walkers: walkers)
                    } label: {
                        LabeledContent("遛狗人列表", value: "\(walkers.count) 人")
                    }

                    Button {
                        showImportFilePicker = true
                    } label: {
                        Label("导入 .dogwalk 或 GPX 文件", systemImage: "tray.and.arrow.down")
                    }

                    Button {
                        do {
                            backupURL = try TransferImportExportService.exportFullBackup(context: context)
                        } catch {
                            infoMessage = "导出失败：\(error.localizedDescription)"
                        }
                    } label: {
                        Label("生成全量数据备份（.dogwalk）", systemImage: "externaldrive.badge.plus")
                    }

                    if let backupURL {
                        ShareLink(item: backupURL) {
                            Label("分享或保存备份文件", systemImage: "square.and.arrow.up")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                // 5. Agent 开放生态（L0-L3）
                Section {
                    NavigationLink {
                        AgentEcosystemSettingsView()
                    } label: {
                        HStack {
                            Label("开放给个人 Agent（MCP / 同步目录）", systemImage: "cpu")
                            Spacer()
                            if !agentSync.pendingProposals.isEmpty {
                                Text("\(agentSync.pendingProposals.count) 待确认")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.orange, in: Capsule())
                                    .foregroundStyle(.white)
                            } else {
                                Text(settings.agentSyncEnabled ? "已开启" : "未开启")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Agent 生态")
                } footer: {
                    Text("零账号、零服务器。支持将脱敏后的结构化 JSON / GPX / Markdown 增量写出到 iCloud Drive 或 NAS 目录，供 Claude Code / OpenViking / dogwalk-mcp 自由读取。")
                }

                Section("关于") {
                    LabeledContent("应用名称", value: "带狗去 - 遛狗、旅行、记录")
                    LabeledContent("数据格式", value: "DogWalk Open Format v\(DogWalkSchema.version)")
                    LabeledContent("隐私模式", value: "纯本机存储，无云端账号与统计 SDK")
                }
            }
            .navigationTitle("设置")
            .fileImporter(
                isPresented: $showImportFilePicker,
                allowedContentTypes: [.json, .xml, UTType(filenameExtension: "dogwalk") ?? .data, UTType(filenameExtension: "gpx") ?? .xml],
                allowsMultipleSelection: false
            ) { result in
                if case let .success(urls) = result, let url = urls.first {
                    do {
                        pendingImportPreview = try TransferImportExportService.parseImportFile(url: url, context: context)
                    } catch {
                        infoMessage = "导入失败：\(error.localizedDescription)"
                    }
                }
            }
            .sheet(isPresented: $showHealthKitImport) {
                HealthKitImportSheet()
            }
            .sheet(isPresented: $showHealthKitDisclosure) {
                HealthKitDisclosureView()
            }
            .alert("提示", isPresented: Binding(
                get: { infoMessage != nil },
                set: { if !$0 { infoMessage = nil } }
            )) {
                Button("好的", role: .cancel) {}
            } message: {
                Text(infoMessage ?? "")
            }
            .onChange(of: settings.hkWriteMode) { _, _ in session.syncDogsCatalogToWatch() }
            .onChange(of: settings.unwalkedReminderEnabled) { _, _ in session.afterDataChanged(context: context) }
            .onChange(of: settings.unwalkedReminderHour) { _, _ in session.afterDataChanged(context: context) }
            .onChange(of: settings.poopOverdueReminderEnabled) { _, _ in session.afterDataChanged(context: context) }
            .onChange(of: settings.poopOverdueHours) { _, _ in session.afterDataChanged(context: context) }
        }
    }

    private func captureHomeLocation() {
        session.requestSingleLocationForHome { coord, label in
            if let coord {
                settings.setHome(coordinate: coord, label: label)
                infoMessage = "已将常住地设为：\(label)。旅行建议与 Agent 家附近隐私区将以此坐标为基准。"
            } else {
                infoMessage = label
            }
        }
    }
}

// MARK: - 快捷指令 / 操作按钮 / NFC 自动化引导页

struct ShortcutsGuideView: View {
    var body: some View {
        List {
            Section {
                ShortcutsLink()
                    .shortcutsLinkStyle(.automatic)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            } header: {
                Text("在「快捷指令」App 中查看")
            } footer: {
                Text("以下所有动作均基于系统原生 App Intents，支持 iPhone 操作按钮、控制中心、锁屏按钮、Siri 语音与 NFC 贴纸自动化。")
            }

            Section("内置动作清单") {
                shortcutRow(icon: "figure.walk", title: "开始遛狗", detail: "一键开遛，推荐绑到 iPhone / Watch Ultra 操作按钮或门口 NFC 贴纸。")
                shortcutRow(icon: "stop.circle", title: "结束遛狗", detail: "结束当前遛狗并返回时长、距离文本摘要，方便串联其他快捷指令。")
                shortcutRow(icon: "drop.fill", title: "记一次尿尿", detail: "遛狗中自动打在轨迹上；在家/阳台没开遛狗也能独立记入当天。")
                shortcutRow(icon: "leaf.fill", title: "记一次便便", detail: "支持可选 1–7 性状评分，适合阳台如厕训练。")
                shortcutRow(icon: "scalemass", title: "记录狗狗体重", detail: "语音或快捷指令快速录入体重（kg）。")
                shortcutRow(icon: "pawprint.fill", title: "查今日遛狗摘要 / 查上次便便时间", detail: "支持 Siri 语音问询或早晚定时播报。")
            }

            Section("推荐零摩擦玩法") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. 门口牵引绳挂钩贴一张 NFC 标签")
                        .font(.subheadline.weight(.semibold))
                    Text("在系统「快捷指令 → 自动化 → NFC」里绑定「开始遛狗」，出门手机一碰即开录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("2. 控制中心加 3 个快捷按钮")
                        .font(.subheadline.weight(.semibold))
                    Text("下滑控制中心 → 添加控制项 → 搜索「带狗去」，放入「开始遛狗」「记尿尿」「记便便」。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("3. Apple Watch Ultra 操作按钮")
                        .font(.subheadline.weight(.semibold))
                    Text("在 Watch 设置 → 操作按钮 → 体能训练中选择「带狗去」，抬腕一按直接开遛。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("快捷指令与一键触发")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func shortcutRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Apple 健康（HealthKit）显式披露说明页（Guideline 2.5.1）

struct HealthKitDisclosureView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("读取的 Apple 健康（HealthKit）数据") {
                    Text("• 户外步行体能训练与 GPS 路线：用于在你忘记打开本 App 时，手动补录历史步行记录。")
                    Text("• 人端心率与活动距离：仅作为遛狗者本人的运动参考展示，不代表狗狗的心率或真实奔跑里程。")
                }
                Section("写入的 Apple 健康（HealthKit）数据") {
                    Text("• 当你通过 Apple Watch 或开启同步开关的 iPhone 模式完成一次遛狗时，本 App 会向 Apple 健康写入一条户外步行训练及 GPS 路线，以便计入你的个人运动圆环。")
                }
                Section("隐私与数据主权承诺") {
                    Text("• 本 App 不包含任何账号体系、云端后端或第三方统计 SDK。")
                    Text("• 从 Apple 健康读取的数据仅保存在你自己的设备本地，绝不上传给开发者或任何第三方广告/分析平台。")
                    Text("• 若你主动开启「Agent 开放文件夹」，请仅选择你信任的本机、iCloud Drive 或私有 NAS 目录，并建议保持开启“家附近隐私区”。")
                }
            }
            .font(.subheadline)
            .navigationTitle("Apple 健康数据说明")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - 从 Apple 健康补录历史步行

struct HealthKitImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(HealthKitManager.self) private var health
    @Environment(WalkSessionManager.self) private var session
    @Environment(AppSettingsStore.self) private var settings

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkerEntity.createdAt) private var walkers: [WalkerEntity]
    @Query private var existingWalks: [WalkEntity]

    @State private var importingWorkoutID: UUID?

    private var existingHKIDs: Set<UUID> {
        Set(existingWalks.compactMap(\.hkWorkoutID))
    }

    var body: some View {
        NavigationStack {
            Group {
                if health.isLoading {
                    ProgressView("正在读取最近 30 天 Apple 健康步行记录…")
                } else if health.recentWalkingWorkouts.isEmpty {
                    ContentUnavailableView(
                        "未找到步行训练",
                        systemImage: "heart.slash",
                        description: Text("请确认已在「设置 → Apple 健康」中允许读取体能训练与路线，或先完成一次户外步行。")
                    )
                } else {
                    List(health.recentWalkingWorkouts, id: \.uuid) { workout in
                        let imported = existingHKIDs.contains(workout.uuid)
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ChineseFormat.dateTime(workout.startDate))
                                    .font(.subheadline.weight(.semibold))
                                let dist = health.distanceMeters(for: workout).map(ChineseFormat.distance) ?? "无距离"
                                Text("\(ChineseFormat.duration(workout.duration)) · \(dist) · \(workout.sourceRevision.source.name)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if imported {
                                Text("已导入")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            } else if importingWorkoutID == workout.uuid {
                                ProgressView()
                            } else {
                                Button("导入") {
                                    Task { await importWorkout(workout) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .navigationTitle("从 Apple 健康补录")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                await health.loadRecentWalkingWorkouts(days: 30)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
    }

    private func importWorkout(_ workout: HKWorkout) async {
        importingWorkoutID = workout.uuid
        defer { importingWorkoutID = nil }
        let activeDog = dogs.first { $0.id == settings.selectedDogID } ?? dogs.first
        let me = walkers.first(where: \.isMe) ?? walkers.first
        let dto = await health.convertToWalkDTO(
            workout,
            dogIDs: activeDog.map { [$0.id] } ?? [],
            walkerID: me?.id,
            walkerName: me?.name ?? "我"
        )
        let envelope = DogWalkTransferEnvelope(walks: [dto])
        TransferImportExportService.commitImport(envelope: envelope, overrideDogIDs: nil, overrideWalker: me, context: context)
        session.afterDataChanged(context: context)
    }
}

// MARK: - 遛狗人管理（多人预留接口）

struct WalkersManagerView: View {
    let walkers: [WalkerEntity]
    @Environment(\.modelContext) private var context
    @State private var showAdd = false
    @State private var name = ""

    var body: some View {
        List {
            Section {
                ForEach(walkers) { w in
                    HStack {
                        Text(w.name)
                        Spacer()
                        if w.isMe {
                            Text("本人")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
                .onDelete { offsets in
                    for idx in offsets where !walkers[idx].isMe {
                        context.delete(walkers[idx])
                    }
                    try? context.save()
                }
            } footer: {
                Text("别人帮你遛狗后，将导出的 .dogwalk 或 GPX 文件发给你导入，即可标记对应的遛狗人。")
            }
        }
        .navigationTitle("遛狗人管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showAdd = true } label: { Image(systemName: "plus") }
            }
        }
        .alert("添加遛狗人", isPresented: $showAdd) {
            TextField("例如：家人 / 朋友 / 寄养阿姨", text: $name)
            Button("添加") {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                context.insert(WalkerEntity(name: trimmed, isMe: false))
                try? context.save()
                name = ""
            }
            Button("取消", role: .cancel) { name = "" }
        }
    }
}

// MARK: - Agent 开放读取配置与 inbox 提议审核页

struct AgentEcosystemSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(AgentExportService.self) private var agentSync

    @State private var showFolderPicker = false
    @State private var folderError: String?

    var body: some View {
        @Bindable var bindSettings = settings

        Form {
            Section {
                Toggle("开启 Agent 同步文件夹", isOn: $bindSettings.agentSyncEnabled)
                Button {
                    showFolderPicker = true
                } label: {
                    LabeledContent("同步目录") {
                        Text(settings.agentFolderName.isEmpty ? "点击选择文件夹" : settings.agentFolderName)
                            .foregroundStyle(settings.agentFolderName.isEmpty ? Color.accentColor : .secondary)
                    }
                }

                if settings.agentSyncEnabled && !settings.agentFolderName.isEmpty {
                    Button {
                        agentSync.syncNow(context: context, settings: settings)
                    } label: {
                        HStack {
                            Label("立即增量写出到目录", systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if agentSync.isSyncing { ProgressView() }
                        }
                    }
                }

                if let last = settings.agentLastSyncDate {
                    LabeledContent("最近写出", value: ChineseFormat.dateTime(last))
                }
                if let err = agentSync.lastSyncError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("L2 同步目录（推荐选 iCloud Drive 或挂载的 NAS）")
            } footer: {
                Text("App 仅将开放格式文件（llms.txt、manifest.json、index.json、walks/*.json/.md/.gpx）写出到你选定的目录，本身不上传任何云端服务器。")
            }

            Section("位置隐私分级（防云端大模型泄露住址）") {
                Picker("脱敏模式", selection: $bindSettings.agentPrivacy.mode) {
                    ForEach(AgentPrivacyMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                Text(settings.agentPrivacy.mode.detailText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if settings.agentPrivacy.mode == .homeRadius {
                    Stepper("家附近隐私半径：\(Int(settings.agentPrivacy.homeRadiusMeters)) 米",
                            value: $bindSettings.agentPrivacy.homeRadiusMeters,
                            in: 50...1000,
                            step: 50)
                    if settings.homeCoordinate == nil {
                        Text("提醒：你尚未在「设置 → 常住地」设置家的坐标，设置后隐私区才会生效。")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            }

            Section("开放导出的类别") {
                Toggle("GPS 轨迹与 GPX 文件", isOn: $bindSettings.agentPrivacy.includeRoutes)
                Toggle("排泄记录（尿尿 / 便便性状）", isOn: $bindSettings.agentPrivacy.includePottyEvents)
                Toggle("体重记录", isOn: $bindSettings.agentPrivacy.includeWeights)
                Toggle("社会化清单进度", isOn: $bindSettings.agentPrivacy.includeSocialization)
                Toggle("旅行日记", isOn: $bindSettings.agentPrivacy.includeTrips)
            }

            Section {
                if agentSync.pendingProposals.isEmpty {
                    HStack {
                        Text("暂无待确认的 Agent 写入提议")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("刷新") {
                            agentSync.refreshInbox(settings: settings)
                        }
                        .font(.caption)
                    }
                } else {
                    ForEach(agentSync.pendingProposals) { p in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("来自：\(p.proposedBy)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                                Spacer()
                                Text(ChineseFormat.dateTime(p.timestamp))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(proposalSummary(p))
                                .font(.subheadline)
                            HStack(spacing: 12) {
                                Button("采纳并入库") {
                                    agentSync.acceptProposal(p, context: context, settings: settings)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button("忽略删除", role: .destructive) {
                                    agentSync.rejectProposal(p, settings: settings)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                Text("收件箱 inbox/（Agent 写入需经你确认）")
            } footer: {
                Text("dogwalk-mcp 或外部 Agent 永远无法直接修改主库，只能往 inbox/ 写草案，由你在这里审核采纳。")
            }
        }
        .navigationTitle("Agent 开放读取")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showFolderPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case let .success(urls) = result, let url = urls.first {
                do {
                    try agentSync.saveFolderSelection(url: url, settings: settings)
                    agentSync.syncNow(context: context, settings: settings)
                } catch {
                    folderError = error.localizedDescription
                }
            }
        }
        .alert("目录授权失败", isPresented: Binding(
            get: { folderError != nil },
            set: { if !$0 { folderError = nil } }
        )) {
            Button("好的", role: .cancel) {}
        } message: {
            Text(folderError ?? "")
        }
        .onAppear {
            agentSync.refreshInbox(settings: settings)
        }
    }

    private func proposalSummary(_ p: AgentInboxProposal) -> String {
        switch p.kind {
        case .walkEvent:
            return "记录事件：\(p.eventType?.displayName ?? "备注") \(p.text ?? "")"
        case .weight:
            return "记录体重：\(p.weightKg.map(ChineseFormat.weight) ?? "—") \(p.text ?? "")"
        case .tripNote:
            return "追加旅行日记：\(p.text ?? "")"
        case .walkNote:
            return "补充遛狗备注：\(p.text ?? "")"
        case .uiLayout:
            let themeName = p.uiLayout?.theme.displayName ?? "默认主题"
            let watchCount = p.uiLayout?.watchLayout.quickSocialTitles.count ?? 0
            let briefing = p.uiLayout?.agentBriefing.map { " · 贴士「\($0.title)」" } ?? ""
            return "界面编排提议：切换「\(themeName)」\(briefing)，手表置顶 \(watchCount) 项社会化。\(p.text ?? "")"
        }
    }
}
