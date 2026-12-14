import DogWalkCore
import SwiftData
import SwiftUI

private enum RootSheet: Identifiable {
    case activeWalk
    case importPreview(ImportPreviewSummary)

    var id: String {
        switch self {
        case .activeWalk:
            return "active-walk"
        case .importPreview(let summary):
            return "import-\(summary.id.uuidString)"
        }
    }
}

struct RootTabView: View {
    @Binding var pendingImportPreview: ImportPreviewSummary?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session
    @Environment(AgentExportService.self) private var agentSync

    @State private var selectedTab: AppTabKind = .walks
    @State private var hasAppliedDefaultTab = false
    @State private var activeSheet: RootSheet?

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    private var visibleTabs: [AgentTabConfig] {
        let enabled = settings.uiLayout.effectiveNavigationTabs.filter(\.enabled)
        return enabled.isEmpty ? AgentUILayoutSpec.defaultTabs : enabled
    }

    private var isShowingActiveWalk: Bool {
        if case .activeWalk = activeSheet { return true }
        return false
    }

    private var showActiveWalkBinding: Binding<Bool> {
        Binding(
            get: { isShowingActiveWalk },
            set: { show in
                if show {
                    activeSheet = .activeWalk
                } else if case .activeWalk = activeSheet {
                    activeSheet = nil
                    session.shouldPresentActiveWalk = false
                }
            }
        )
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(visibleTabs) { tab in
                Tab(
                    tab.customTitle ?? tab.kind.defaultTitle,
                    systemImage: tab.customSymbol ?? tab.kind.defaultSymbol,
                    value: tab.kind
                ) {
                    tabContent(for: tab.kind)
                }
            }
        }
        .tint(palette.accent)
        .fontDesign(palette.fontDesign)
        .modifier(ActiveWalkBottomAccessoryModifier(
            isEnabled: session.isRecording && !isShowingActiveWalk
        ) {
            activeWalkAccessoryBar
        })
        .sheet(item: $activeSheet, onDismiss: {
            if pendingImportPreview != nil {
                pendingImportPreview = nil
            }
            if session.shouldPresentActiveWalk {
                session.shouldPresentActiveWalk = false
            }
        }) { sheet in
            switch sheet {
            case .activeWalk:
                ActiveWalkView()
                    .tint(palette.accent)
                    .interactiveDismissDisabled(false)
            case .importPreview(let preview):
                ImportReviewSheet(preview: preview)
                    .tint(palette.accent)
            }
        }
        .onAppear {
            if !hasAppliedDefaultTab {
                hasAppliedDefaultTab = true
                #if DEBUG
                if let demoTab = StoreDemoFixtureLoader.requestedTab,
                   visibleTabs.contains(where: { $0.kind == demoTab }) {
                    selectedTab = demoTab
                    return
                }
                #endif
                if let def = settings.uiLayout.defaultTab, visibleTabs.contains(where: { $0.kind == def }) {
                    selectedTab = def
                } else if let first = visibleTabs.first {
                    selectedTab = first.kind
                }
            }
        }
        .onChange(of: visibleTabs.map(\.kind)) { _, kinds in
            if !kinds.contains(selectedTab), let first = kinds.first {
                selectedTab = first
            }
        }
        .onChange(of: pendingImportPreview?.id) { _, _ in
            if let preview = pendingImportPreview {
                activeSheet = .importPreview(preview)
            }
        }
        .onChange(of: session.shouldPresentActiveWalk) { _, shouldOpen in
            if shouldOpen && session.isRecording {
                activeSheet = .activeWalk
            }
        }
        .onChange(of: session.isRecording) { _, recording in
            if !recording, case .activeWalk = activeSheet {
                activeSheet = nil
                session.shouldPresentActiveWalk = false
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                session.processPendingWidgetCommands()
                agentSync.refreshInbox(settings: settings, context: context)
                if session.shouldPresentActiveWalk && session.isRecording {
                    activeSheet = .activeWalk
                }
            }
        }
    }

    @ViewBuilder
    private func tabContent(for kind: AppTabKind) -> some View {
        switch kind {
        case .walks:
            WalksHomeView(
                showActiveWalkSheet: showActiveWalkBinding,
                onSwitchTab: { selectedTab = $0 }
            )
        case .footprints:
            FootprintsAndTripsView()
        case .dogs:
            DogsHubView()
        case .settings:
            SettingsView(pendingImportPreview: $pendingImportPreview)
        }
    }

    private var activeWalkAccessoryBar: some View {
        Button {
            activeSheet = .activeWalk
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(session.isPaused ? Color.orange : palette.accent)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.isPaused ? "已暂停 · \(session.activeDogName)" : "正在遛 \(session.activeDogName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(ChineseFormat.clockTimer(TimeInterval(session.activeElapsedSeconds))) · \(ChineseFormat.distance(session.activeDistanceMeters))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("展开")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.accent.opacity(0.16), in: Capsule())
                    .foregroundStyle(palette.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开正在进行的遛狗界面")
    }
}

private struct ActiveWalkBottomAccessoryModifier<Accessory: View>: ViewModifier {
    let isEnabled: Bool
    @ViewBuilder let accessory: () -> Accessory

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: isEnabled) {
                accessory()
            }
        } else {
            content.safeAreaInset(edge: .bottom) {
                if isEnabled {
                    accessory()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
        }
    }
}
