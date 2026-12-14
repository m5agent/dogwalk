import DogWalkCore
import MapKit
import SwiftData
import SwiftUI

struct ActiveWalkView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \SocialItemEntity.sortOrder) private var socialItems: [SocialItemEntity]

    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var showPoopSheet = false
    @State private var showSocialSheet = false
    @State private var showEndConfirm = false
    @State private var finishNote = ""

    private var capStatus: SessionCapStatus {
        ExerciseGoalEngine.evaluateSessionCap(
            activeSeconds: session.activeElapsedSeconds,
            singleWalkCapMinutes: session.activePuppyCapMinutes
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                liveMapSection
                controlsPanel
            }
            .navigationTitle("遛狗中 · \(session.activeDogName)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("收起") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Text(session.activeSource == .watch ? "Apple Watch 联动" : "iPhone 记录")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showPoopSheet) {
                QuickPoopSheet { score, note in
                    session.logQuickEvent(type: .poop, stoolScore: score, note: note)
                }
            }
            .sheet(isPresented: $showSocialSheet) {
                QuickSocialPickerSheet(items: socialItems) { item, reaction in
                    session.logQuickEvent(type: .social, socialItemID: item.id, reaction: reaction, note: item.title)
                }
            }
            .alert("结束并保存这次遛狗？", isPresented: $showEndConfirm) {
                TextField("备注（可选）", text: $finishNote)
                Button("保存结束") {
                    let noteText = finishNote.isEmpty ? nil : finishNote
                    Task {
                        _ = await session.finishWalk(note: noteText)
                        dismiss()
                    }
                }
                Button("放弃本次", role: .destructive) {
                    Task {
                        await session.discardActiveWalk()
                        dismiss()
                    }
                }
                Button("继续遛", role: .cancel) {}
            } message: {
                Text("时长 \(ChineseFormat.duration(TimeInterval(session.activeElapsedSeconds)))，距离 \(ChineseFormat.distance(session.activeDistanceMeters))。")
            }
            .alert("看起来已经到家？", isPresented: Binding(
                get: { session.autoEndSuggestion != nil },
                set: { if !$0 { session.autoEndSuggestion = nil } }
            )) {
                Button("结束并保存") {
                    session.autoEndSuggestion = nil
                    Task {
                        _ = await session.finishWalk()
                        dismiss()
                    }
                }
                Button("继续遛狗", role: .cancel) {
                    session.autoEndSuggestion = nil
                }
            } message: {
                Text(session.autoEndSuggestion?.message ?? "")
            }
        }
    }

    private var liveMapSection: some View {
        let coords = session.activePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return Map(position: $camera) {
            UserAnnotation()
            if coords.count > 1 {
                MapPolyline(coordinates: coords)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            ForEach(session.activeEvents) { ev in
                if let lat = ev.latitude, let lon = ev.longitude {
                    Annotation(ev.type.displayName, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon)) {
                        Image(systemName: ev.type.systemImage)
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(6)
                            .background(eventColor(ev.type), in: Circle())
                    }
                }
            }
        }
        .mapControls {
            MapUserLocationButton()
            MapCompass()
        }
        .frame(maxHeight: .infinity)
    }

    private var controlsPanel: some View {
        VStack(spacing: 16) {
            if let cap = session.activePuppyCapMinutes {
                capBanner(capMinutes: cap)
            }

            // 计时 + 距离 + 实时排泄计数
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("遛狗时长")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ChineseFormat.clockTimer(TimeInterval(session.activeElapsedSeconds)))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("距离")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(ChineseFormat.distance(session.activeDistanceMeters))
                        .font(.title2.weight(.semibold).monospacedDigit())
                }
            }

            // 单手超大打点按钮
            HStack(spacing: 10) {
                bigEventButton(
                    title: "尿尿",
                    count: session.activeEvents.filter { $0.type == .pee }.count,
                    icon: "drop.fill",
                    tint: .blue
                ) {
                    session.logQuickEvent(type: .pee)
                }

                bigEventButton(
                    title: "便便",
                    count: session.activeEvents.filter { $0.type == .poop }.count,
                    icon: "leaf.fill",
                    tint: .brown
                ) {
                    showPoopSheet = true
                }

                bigEventButton(
                    title: "社会化",
                    count: session.activeEvents.filter { $0.type == .social }.count,
                    icon: "sparkles",
                    tint: .purple
                ) {
                    showSocialSheet = true
                }
            }

            // 暂停 / 结束控制
            HStack(spacing: 12) {
                Button {
                    session.togglePause()
                } label: {
                    Label(session.isPaused ? "继续" : "暂停", systemImage: session.isPaused ? "play.fill" : "pause.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Button {
                    showEndConfirm = true
                } label: {
                    Label("结束保存", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18)
        .background(Color(.systemBackground))
    }

    private func capBanner(capMinutes: Int) -> some View {
        let ratio = min(1.0, Double(session.activeElapsedSeconds) / Double(max(1, capMinutes * 60)))
        let barColor: Color
        let labelText: String
        switch capStatus {
        case .normal:
            barColor = Color.accentColor
            labelText = "幼犬单次建议上限：\(capMinutes) 分钟"
        case .approaching(let rem):
            barColor = .orange
            labelText = "即将到达幼犬上限（剩余约 \(max(1, rem / 60)) 分钟）"
        case .exceeded:
            barColor = .red
            labelText = "已超出幼犬建议上限（\(capMinutes) 分钟），建议返程休息"
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(labelText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(barColor)
            ProgressView(value: ratio)
                .tint(barColor)
        }
    }

    private func bigEventButton(title: String, count: Int, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                Text(count > 0 ? "\(title) \(count)" : title)
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(tint)
        }
        .buttonStyle(.plain)
    }

    private func eventColor(_ type: WalkEventType) -> Color {
        switch type {
        case .pee: .blue
        case .poop: .brown
        case .social: .purple
        case .photo: .orange
        case .note: .gray
        }
    }
}

struct QuickSocialPickerSheet: View {
    let items: [SocialItemEntity]
    let onPick: (SocialItemEntity, SocialReaction) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reaction: SocialReaction = .calm
    @State private var searchText = ""

    private var filtered: [SocialItemEntity] {
        if searchText.isEmpty { return items }
        return items.filter { $0.title.localizedCaseInsensitiveContains(searchText) || $0.category.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("狗狗反应", selection: $reaction) {
                    ForEach(SocialReaction.allCases) { r in
                        Text(r.displayName).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                List(filtered) { item in
                    Button {
                        onPick(item, reaction)
                        dismiss()
                    } label: {
                        HStack {
                            Text(item.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(item.category)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .searchable(text: $searchText, prompt: "搜索遇到的场景或对象")
            }
            .navigationTitle("记录社会化接触")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
