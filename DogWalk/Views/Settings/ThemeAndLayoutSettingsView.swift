import DogWalkCore
import SwiftData
import SwiftUI

struct ThemeAndLayoutSettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \SocialItemEntity.sortOrder) private var socialItems: [SocialItemEntity]

    @State private var greetingDraft = ""
    @State private var watchIdleTipDraft = ""
    @State private var showResetConfirm = false

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    var body: some View {
        @Bindable var bindSettings = settings

        Form {
            // 1. 内置主题画廊
            Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(AppThemePreset.allCases) { preset in
                        themeSwatchCard(preset)
                    }
                }
                .padding(.vertical, 6)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

                Picker("卡片圆角风格", selection: $bindSettings.uiLayout.cornerStyle) {
                    ForEach(CardCornerStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
            } header: {
                Text("视觉主题")
            } footer: {
                Text("切换主题会立即改变整体色调与卡片氛围；如偏好深色暗钛风可选「星夜 Ultra」，偏好温馨手账风推荐「暖阳草坪」或「燕麦奶咖」。")
            }

            // 2. 手机首页模块自由编排（同时向 Agent 开放同套 JSON 协议）
            Section {
                ForEach($bindSettings.uiLayout.phoneHomeModules) { $mod in
                    Toggle(mod.kind.displayName, isOn: $mod.enabled)
                }
                .onMove { from, to in
                    settings.uiLayout.phoneHomeModules.move(fromOffsets: from, toOffset: to)
                    commitLayoutChange()
                }
            } header: {
                HStack {
                    Text("iPhone 首页模块编排")
                    Spacer()
                    EditButton().font(.caption)
                }
            } footer: {
                Text("支持开关与上下拖拽排序。你的个人 Agent 也可以通过 dogwalk-mcp 的 propose_ui_layout 提交布局建议，经你确认后生效。")
            }

            // 3. 个性化问候与 Agent 贴士卡
            Section("个性化问候与贴士卡") {
                TextField("自定义首页问候（留空则按早中晚自动问候）", text: $greetingDraft)
                    .onSubmit {
                        settings.uiLayout.customGreeting = greetingDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : greetingDraft
                        commitLayoutChange()
                    }
                if let briefing = settings.uiLayout.agentBriefing {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前 Agent 贴士：\(briefing.title)")
                            .font(.caption.weight(.semibold))
                        Text(briefing.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("清除当前 Agent 贴士卡", role: .destructive) {
                        settings.uiLayout.agentBriefing = nil
                        commitLayoutChange()
                    }
                }
            }

            // 4. Apple Watch 界面内容编排
            Section {
                Picker("手表开遛默认页面", selection: $bindSettings.uiLayout.watchLayout.defaultActivePage) {
                    Text("控制屏（计时与距离）").tag(0)
                    Text("快速打点屏（尿/便/社会化）").tag(1)
                    Text("状态屏（连接与心率）").tag(2)
                }

                ForEach(WatchQuickButtonKind.allCases) { kind in
                    let isOn = settings.uiLayout.watchLayout.quickButtons.contains(kind)
                    Toggle("打点按钮：\(kind.displayName)", isOn: Binding(
                        get: { isOn },
                        set: { enabled in
                            var list = settings.uiLayout.watchLayout.quickButtons
                            if enabled, !list.contains(kind) {
                                list.append(kind)
                            } else if !enabled, list.count > 1 {
                                list.removeAll { $0 == kind }
                            }
                            settings.uiLayout.watchLayout.quickButtons = list
                            commitLayoutChange()
                        }
                    ))
                }

                TextField("手表待机提示语（可由 Agent 写入）", text: $watchIdleTipDraft)
                    .onSubmit {
                        settings.uiLayout.watchLayout.idleTipText = watchIdleTipDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : watchIdleTipDraft
                        commitLayoutChange()
                    }

                NavigationLink {
                    WatchQuickSocialPickerView(socialItems: socialItems) {
                        commitLayoutChange()
                    }
                } label: {
                    LabeledContent("手表置顶社会化项", value: "\(settings.uiLayout.watchLayout.quickSocialTitles.count) 项")
                }
            } header: {
                Text("Apple Watch 放置内容")
            } footer: {
                Text("修改后自动通过 WatchConnectivity 同步到 Apple Watch；Agent 也可自动把狗狗尚未达标的社会化项置顶到手表打点列表。")
            }

            Section {
                Button("恢复默认温馨主题与布局", role: .destructive) {
                    showResetConfirm = true
                }
            }
        }
        .navigationTitle("主题与界面编排")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            greetingDraft = settings.uiLayout.customGreeting ?? ""
            watchIdleTipDraft = settings.uiLayout.watchLayout.idleTipText ?? ""
        }
        .onChange(of: settings.uiLayout.theme) { _, _ in commitLayoutChange() }
        .onChange(of: settings.uiLayout.cornerStyle) { _, _ in commitLayoutChange() }
        .onChange(of: settings.uiLayout.phoneHomeModules) { _, _ in commitLayoutChange() }
        .onChange(of: settings.uiLayout.watchLayout.defaultActivePage) { _, _ in commitLayoutChange() }
        .confirmationDialog("恢复默认主题与手机/手表布局？", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("恢复默认", role: .destructive) {
                settings.resetUILayoutToDefault()
                greetingDraft = ""
                watchIdleTipDraft = ""
                commitLayoutChange()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func themeSwatchCard(_ preset: AppThemePreset) -> some View {
        let previewPalette = DogWalkThemePalette.resolve(
            spec: AgentUILayoutSpec(theme: preset, cornerStyle: .cozy),
            systemScheme: preset == .ultraNight ? .dark : .light
        )
        let selected = settings.uiLayout.theme == preset

        return Button {
            settings.uiLayout.theme = preset
            settings.uiLayout.customAccentHex = nil
            commitLayoutChange()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(previewPalette.accent).frame(width: 18, height: 18)
                    Circle().fill(previewPalette.secondaryAccent).frame(width: 14, height: 14)
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(previewPalette.accent)
                    }
                }
                Text(preset.displayName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(previewPalette.primaryText)
                Text(preset.subtitle)
                    .font(.caption2)
                    .foregroundStyle(previewPalette.secondaryText)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(previewPalette.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(selected ? previewPalette.accent : previewPalette.cardBorder, lineWidth: selected ? 2.2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func commitLayoutChange() {
        settings.uiLayout.updatedAt = .now
        session.syncDogsCatalogToWatch()
        AgentExportService.shared.syncNow(context: context, settings: settings)
    }
}

struct WatchQuickSocialPickerView: View {
    let socialItems: [SocialItemEntity]
    let onChanged: () -> Void

    @Environment(AppSettingsStore.self) private var settings

    var body: some View {
        List(socialItems) { item in
            let pinned = settings.uiLayout.watchLayout.quickSocialTitles.contains(item.title)
            Button {
                var list = settings.uiLayout.watchLayout.quickSocialTitles
                if pinned {
                    if list.count > 1 { list.removeAll { $0 == item.title } }
                } else {
                    list.append(item.title)
                }
                settings.uiLayout.watchLayout.quickSocialTitles = list
                onChanged()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).foregroundStyle(.primary)
                        Text(item.category).font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if pinned {
                        Image(systemName: "pin.fill").foregroundStyle(Color.accentColor)
                    }
                }
            }
        }
        .navigationTitle("手表置顶社会化项")
        .navigationBarTitleDisplayMode(.inline)
    }
}
