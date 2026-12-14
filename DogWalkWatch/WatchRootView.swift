import DogWalkCore
import SwiftUI

struct WatchRootView: View {
    @Environment(WatchWorkoutManager.self) private var manager
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    @State private var activePage = 1
    @State private var showSocialSheet = false
    @State private var showStoolSheet = false
    @State private var showEndConfirmSheet = false

    private var themeAccent: Color {
        if let hex = manager.watchLayout.accentHex, let c = watchColor(hex: hex) {
            return c
        }
        return Color(red: 1.0, green: 0.42, blue: 0.17)
    }

    private var themeBackground: Color? {
        guard let hex = manager.watchLayout.backgroundHex else { return nil }
        return watchColor(hex: hex)
    }

    var body: some View {
        Group {
            if manager.isRecording {
                activeSessionView
            } else {
                idleHomeView
            }
        }
        .background {
            if let bg = themeBackground {
                bg.ignoresSafeArea()
            }
        }
        .onAppear {
            #if DEBUG
            if let flag = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--store-demo-watch=") }) {
                let mode = String(flag.dropFirst("--store-demo-watch=".count))
                switch mode {
                case "controls": activePage = 0
                case "active": activePage = 1
                case "status": activePage = 2
                default: break
                }
            }
            #endif
        }
        .onChange(of: manager.isRecording) { _, recording in
            if recording {
                let maxIdx = max(0, manager.watchLayout.effectivePageOrder.count - 1)
                activePage = min(manager.watchLayout.defaultActivePage, maxIdx)
            }
        }
        .sheet(isPresented: $showSocialSheet) {
            List(manager.watchLayout.quickSocialTitles, id: \.self) { title in
                Button(title) {
                    manager.logEvent(type: .social, socialTitle: title)
                    showSocialSheet = false
                }
            }
            .navigationTitle("社会化打点")
        }
        .sheet(isPresented: $showStoolSheet) {
            List {
                Button("直接记录（不评分）") {
                    manager.logEvent(type: .poop)
                    showStoolSheet = false
                }
                ForEach(StoolScoreInfo.all, id: \.score) { info in
                    Button(info.label) {
                        manager.logEvent(type: .poop, stoolScore: info.score)
                        showStoolSheet = false
                    }
                }
            }
            .navigationTitle("便便性状")
        }
        .sheet(isPresented: $showEndConfirmSheet) {
            VStack(spacing: 10) {
                Text("结束并保存本次遛狗？")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Text("\(ChineseFormat.duration(TimeInterval(manager.elapsedSeconds))) · \(ChineseFormat.distance(manager.distanceMeters))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Button("确认结束保存") {
                    showEndConfirmSheet = false
                    Task { await manager.endWalk() }
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)

                Button("放弃本次", role: .destructive) {
                    showEndConfirmSheet = false
                    Task { await manager.discardWalk() }
                }
                .buttonStyle(.bordered)

                Button("继续遛狗") {
                    showEndConfirmSheet = false
                }
                .buttonStyle(.bordered)
            }
            .padding()
        }
        .alert("似乎已经到家？", isPresented: Binding(
            get: { manager.autoEndSuggestion != nil },
            set: { if !$0 { manager.autoEndSuggestion = nil } }
        )) {
            Button("结束并保存") {
                manager.autoEndSuggestion = nil
                Task { await manager.endWalk() }
            }
            Button("继续遛", role: .cancel) {
                manager.autoEndSuggestion = nil
            }
        } message: {
            Text(manager.autoEndSuggestion?.message ?? "")
        }
    }

    // MARK: - 待机首页（支持 Agent 自定义主题色、大标题与贴士）

    private var idleHomeView: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "pawprint.fill")
                        .foregroundStyle(themeAccent)
                    Text(manager.watchLayout.idleHeadline ?? manager.selectedDog.name)
                        .font(.headline)
                        .lineLimit(1)
                    if manager.dogs.count > 1 {
                        Button {
                            manager.cycleSelectedDog()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("切换狗狗")
                    }
                }

                if manager.watchLayout.showIdleTip != false {
                    if let tip = manager.watchLayout.idleTipText, !tip.isEmpty {
                        Text(tip)
                            .font(.caption2)
                            .foregroundStyle(themeAccent)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    } else if manager.selectedDog.puppyCapMinutes > 0 {
                        Text("幼犬上限 \(manager.selectedDog.puppyCapMinutes) 分钟")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                Button {
                    let maxIdx = max(0, manager.watchLayout.effectivePageOrder.count - 1)
                    activePage = min(manager.watchLayout.defaultActivePage, maxIdx)
                    Task { await manager.startWalk() }
                } label: {
                    Label("开始遛狗", systemImage: "figure.walk")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(themeAccent)

                if manager.pendingTransferCount > 0 {
                    Button {
                        manager.flushPendingTransfers()
                    } label: {
                        Text("待传 iPhone：\(manager.pendingTransferCount) 条")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                } else if let toast = manager.statusToast {
                    Text(toast)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .navigationTitle("带狗去")
        }
    }

    // MARK: - 遛狗中动态页面编排（支持 Agent 自由排列 controls / quickLog / status）

    private var activeSessionView: some View {
        let pages = manager.watchLayout.effectivePageOrder
        return ZStack(alignment: .top) {
            TabView(selection: $activePage) {
                ForEach(Array(pages.enumerated()), id: \.offset) { idx, pageKind in
                    renderPage(pageKind)
                        .tag(idx)
                }
            }
            .tabViewStyle(.page)

            if let toast = manager.statusToast, !isLuminanceReduced {
                Text(toast)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private func renderPage(_ kind: WatchPageKind) -> some View {
        switch kind {
        case .controls:
            controlsPage
        case .quickLog:
            quickLogPage
        case .status:
            statusPage
        }
    }

    private var displayedTimerText: String {
        if isLuminanceReduced {
            let mins = manager.elapsedSeconds / 60
            return String(format: "%02d:--", mins)
        }
        return ChineseFormat.clockTimer(TimeInterval(manager.elapsedSeconds))
    }

    private var controlsPage: some View {
        let metrics = manager.watchLayout.primaryMetrics
        let compact = manager.watchLayout.compactMetrics == true
        return VStack(spacing: compact ? 5 : 8) {
            if metrics.contains(.duration) || metrics.isEmpty {
                Text(displayedTimerText)
                    .font(.system(size: compact ? 26 : 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(manager.hasAlertedPuppyCap ? .red : .primary)
            }

            HStack(spacing: 8) {
                if metrics.contains(.distance) {
                    Text(ChineseFormat.distance(manager.distanceMeters))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if metrics.contains(.heartRate), manager.heartRateBPM > 0 {
                    Label("\(Int(manager.heartRateBPM))", systemImage: "heart.fill")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.pink)
                }
            }

            if metrics.contains(.puppyCap), manager.selectedDog.puppyCapMinutes > 0 {
                let ratio = min(1.0, Double(manager.elapsedSeconds) / Double(manager.selectedDog.puppyCapMinutes * 60))
                ProgressView(value: ratio)
                    .tint(manager.hasAlertedPuppyCap ? .red : themeAccent)
            }

            HStack(spacing: 8) {
                Button {
                    manager.togglePause()
                } label: {
                    Image(systemName: manager.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(manager.isPaused ? "继续遛狗" : "暂停遛狗")

                Button(role: .destructive) {
                    showEndConfirmSheet = true
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .accessibilityLabel("结束遛狗")
            }
        }
        .padding(.horizontal, 6)
    }

    private var quickLogPage: some View {
        let buttons = manager.watchLayout.quickButtons
        let topTwo = Array(buttons.prefix(2))
        let rest = Array(buttons.dropFirst(2))

        return VStack(spacing: 7) {
            HStack {
                Text(displayedTimerText)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(themeAccent)
                Spacer()
                Text(ChineseFormat.distance(manager.distanceMeters))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 7) {
                ForEach(topTwo) { kind in
                    watchBigButton(kind)
                }
            }
            .frame(height: rest.count >= 2 ? 64 : 74)

            if !rest.isEmpty {
                HStack(spacing: 6) {
                    ForEach(rest) { kind in
                        watchCompactButton(kind)
                    }
                }
            }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func watchBigButton(_ kind: WatchQuickButtonKind) -> some View {
        let baseLabel = manager.watchLayout.label(for: kind)
        switch kind {
        case .pee:
            Button { manager.logEvent(type: .pee) } label: {
                VStack(spacing: 4) {
                    Image(systemName: "drop.fill").font(.title3)
                    let c = manager.events.filter { $0.type == .pee }.count
                    Text(c > 0 ? "\(baseLabel) \(c)" : baseLabel).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.blue)
        case .poop:
            Button { showStoolSheet = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "leaf.fill").font(.title3)
                    let c = manager.events.filter { $0.type == .poop }.count
                    Text(c > 0 ? "\(baseLabel) \(c)" : baseLabel).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)
        case .social:
            Button { showSocialSheet = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.title3)
                    Text(baseLabel).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        case .water:
            Button { manager.logEvent(type: .note, note: "中途喝水") } label: {
                VStack(spacing: 4) {
                    Image(systemName: "cup.and.saucer.fill").font(.title3)
                    Text(baseLabel).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
    }

    @ViewBuilder
    private func watchCompactButton(_ kind: WatchQuickButtonKind) -> some View {
        let baseLabel = manager.watchLayout.label(for: kind)
        switch kind {
        case .pee:
            Button { manager.logEvent(type: .pee) } label: {
                Label(baseLabel, systemImage: "drop.fill").font(.caption2).lineLimit(1).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.blue)
        case .poop:
            Button { showStoolSheet = true } label: {
                Label(baseLabel, systemImage: "leaf.fill").font(.caption2).lineLimit(1).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.brown)
        case .social:
            Button { showSocialSheet = true } label: {
                Label(baseLabel, systemImage: "sparkles").font(.caption2).lineLimit(1).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.purple)
        case .water:
            Button { manager.logEvent(type: .note, note: "中途喝水") } label: {
                Label(baseLabel, systemImage: "cup.and.saucer.fill").font(.caption2).lineLimit(1).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.teal)
        }
    }

    private var statusPage: some View {
        List {
            LabeledContent("狗狗", value: manager.selectedDog.name)
            LabeledContent("健康写入", value: manager.workoutWriteMode.shortName)
            LabeledContent("手机联动", value: manager.isPhoneReachable ? "实时同步" : "独立录制")
            LabeledContent("GPS 点数", value: "\(manager.routePointCount)")
            LabeledContent("人端心率", value: manager.heartRateBPM > 0 ? "\(Int(manager.heartRateBPM)) 次/分" : "—")
        }
        .font(.caption)
    }

    private func watchColor(hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }
}
