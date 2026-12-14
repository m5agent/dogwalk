import DogWalkCore
import SwiftUI

struct WatchRootView: View {
    @Environment(WatchWorkoutManager.self) private var manager
    @State private var activePage = 1
    @State private var showSocialSheet = false
    @State private var showStoolSheet = false
    @State private var showEndConfirmSheet = false

    private let ultraOrange = Color(red: 1.0, green: 0.42, blue: 0.17)

    var body: some View {
        Group {
            if manager.isRecording {
                activeSessionView
            } else {
                idleHomeView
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

    // MARK: - 待机首页（支持 Agent 动态推送的一行贴士）

    private var idleHomeView: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "pawprint.fill")
                        .foregroundStyle(ultraOrange)
                    Text(manager.selectedDog.name)
                        .font(.headline)
                    if manager.dogs.count > 1 {
                        Button {
                            manager.selectedDogIndex = (manager.selectedDogIndex + 1) % manager.dogs.count
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let tip = manager.watchLayout.idleTipText, !tip.isEmpty {
                    Text(tip)
                        .font(.caption2)
                        .foregroundStyle(ultraOrange)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                } else if manager.selectedDog.puppyCapMinutes > 0 {
                    Text("幼犬上限 \(manager.selectedDog.puppyCapMinutes) 分钟")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button {
                    activePage = manager.watchLayout.defaultActivePage
                    Task { await manager.startWalk() }
                } label: {
                    Label("开始遛狗", systemImage: "figure.walk")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(ultraOrange)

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

    // MARK: - 遛狗中三屏左右滑动（按 WatchLayoutSpec 动态配置按钮与指标）

    private var activeSessionView: some View {
        TabView(selection: $activePage) {
            controlsPage.tag(0)
            quickLogPage.tag(1)
            statusPage.tag(2)
        }
        .tabViewStyle(.page)
    }

    private var controlsPage: some View {
        VStack(spacing: 8) {
            Text(ChineseFormat.clockTimer(TimeInterval(manager.elapsedSeconds)))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(manager.hasAlertedPuppyCap ? .red : .primary)

            HStack(spacing: 8) {
                Text(ChineseFormat.distance(manager.distanceMeters))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if manager.watchLayout.primaryMetrics.contains(.heartRate), manager.heartRateBPM > 0 {
                    Label("\(Int(manager.heartRateBPM))", systemImage: "heart.fill")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.pink)
                }
            }

            if manager.selectedDog.puppyCapMinutes > 0 {
                let ratio = min(1.0, Double(manager.elapsedSeconds) / Double(manager.selectedDog.puppyCapMinutes * 60))
                ProgressView(value: ratio)
                    .tint(manager.hasAlertedPuppyCap ? .red : ultraOrange)
            }

            HStack(spacing: 8) {
                Button {
                    manager.togglePause()
                } label: {
                    Image(systemName: manager.isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                // 防误触：弹出二次确认框后再结束
                Button(role: .destructive) {
                    showEndConfirmSheet = true
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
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
                Text(ChineseFormat.clockTimer(TimeInterval(manager.elapsedSeconds)))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(ultraOrange)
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
            .frame(height: 74)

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
        switch kind {
        case .pee:
            Button { manager.logEvent(type: .pee) } label: {
                VStack(spacing: 4) {
                    Image(systemName: "drop.fill").font(.title3)
                    let c = manager.events.filter { $0.type == .pee }.count
                    Text(c > 0 ? "尿 \(c)" : "尿尿").font(.caption.weight(.semibold))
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
                    Text(c > 0 ? "便 \(c)" : "便便").font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.brown)
        case .social:
            Button { showSocialSheet = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.title3)
                    Text("社会化").font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.purple)
        case .water:
            Button { manager.logEvent(type: .note, note: "中途喝水") } label: {
                VStack(spacing: 4) {
                    Image(systemName: "cup.and.saucer.fill").font(.title3)
                    Text("喝水").font(.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.teal)
        }
    }

    @ViewBuilder
    private func watchCompactButton(_ kind: WatchQuickButtonKind) -> some View {
        switch kind {
        case .pee:
            Button { manager.logEvent(type: .pee) } label: {
                Label("尿尿", systemImage: "drop.fill").font(.caption2).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.blue)
        case .poop:
            Button { showStoolSheet = true } label: {
                Label("便便", systemImage: "leaf.fill").font(.caption2).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.brown)
        case .social:
            Button { showSocialSheet = true } label: {
                Label("社会化", systemImage: "sparkles").font(.caption2).frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).tint(.purple)
        case .water:
            Button { manager.logEvent(type: .note, note: "中途喝水") } label: {
                Label("喝水", systemImage: "cup.and.saucer.fill").font(.caption2).frame(maxWidth: .infinity)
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
}
