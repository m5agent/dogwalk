import DogWalkCore
import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case walks
    case footprints
    case dogs
    case settings
}

struct RootTabView: View {
    @Binding var pendingImportPreview: ImportPreviewSummary?

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session
    @Environment(AgentExportService.self) private var agentSync

    @State private var selectedTab: AppTab = .walks
    @State private var showActiveWalkSheet = false

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("遛狗", systemImage: "figure.walk", value: AppTab.walks) {
                WalksHomeView(showActiveWalkSheet: $showActiveWalkSheet)
            }

            Tab("足迹", systemImage: "map", value: AppTab.footprints) {
                FootprintsAndTripsView()
            }

            Tab("狗狗", systemImage: "pawprint.fill", value: AppTab.dogs) {
                DogsHubView()
            }

            Tab("设置", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView(pendingImportPreview: $pendingImportPreview)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if session.isRecording && !showActiveWalkSheet {
                activeWalkFloatingBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 58)
            }
        }
        .sheet(isPresented: $showActiveWalkSheet) {
            ActiveWalkView()
                .interactiveDismissDisabled(false)
        }
        .sheet(item: $pendingImportPreview) { preview in
            ImportReviewSheet(preview: preview)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                session.processPendingWidgetCommands()
                agentSync.refreshInbox(settings: settings)
            }
        }
    }

    private var activeWalkFloatingBar: some View {
        Button {
            showActiveWalkSheet = true
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(session.isPaused ? Color.orange : Color.accentColor)
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.isPaused ? "遛狗已暂停 · \(session.activeDogName)" : "正在遛 \(session.activeDogName)")
                        .font(.subheadline.weight(.semibold))
                    Text("\(ChineseFormat.clockTimer(TimeInterval(session.activeElapsedSeconds))) · \(ChineseFormat.distance(session.activeDistanceMeters))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("展开")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.16), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
    }
}
