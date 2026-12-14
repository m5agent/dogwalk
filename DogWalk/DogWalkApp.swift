import DogWalkCore
import SwiftData
import SwiftUI

@main
struct DogWalkApp: App {
    private let container: ModelContainer
    @State private var settings = AppSettingsStore.shared
    @State private var session = WalkSessionManager.shared
    @State private var health = HealthKitManager.shared
    @State private var agentSync = AgentExportService.shared
    @State private var weather = WeatherService.shared
    @State private var pendingImportPreview: ImportPreviewSummary?
    @State private var openURLError: String?

    init() {
        let sharedContainer = DogWalkModelContainer.makeShared()
        self.container = sharedContainer
        DogWalkModelContainer.seedInitialDataIfNeeded(context: sharedContainer.mainContext)
        WalkSessionManager.shared.attach(modelContext: sharedContainer.mainContext)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(pendingImportPreview: $pendingImportPreview)
                .environment(\.locale, ChineseFormat.locale)
                .environment(settings)
                .environment(session)
                .environment(health)
                .environment(agentSync)
                .environment(weather)
                .tint(Color(hex: settings.uiLayout.customAccentHex ?? settings.uiLayout.theme.defaultAccentHex) ?? .accentColor)
                .preferredColorScheme(settings.uiLayout.theme == .ultraNight ? .dark : nil)
                .onOpenURL { url in
                    handleIncomingURL(url)
                }
                .alert("无法打开文件", isPresented: Binding(
                    get: { openURLError != nil },
                    set: { if !$0 { openURLError = nil } }
                )) {
                    Button("知道了", role: .cancel) {}
                } message: {
                    Text(openURLError ?? "")
                }
        }
        .modelContainer(container)
    }

    @MainActor
    private func handleIncomingURL(_ url: URL) {
        if url.scheme == "dogwalk" {
            let context = container.mainContext
            let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
            let target = dogs.first { $0.id == settings.selectedDogID } ?? dogs.first
            switch url.host {
            case "start":
                if !session.isRecording {
                    let guide = target.map { ExerciseGoalEngine.guidance(for: $0.toDTO()) }
                    session.startPhoneWalk(
                        dogIDs: target.map { [$0.id] } ?? [],
                        dogName: target?.name ?? "狗狗",
                        puppyCapMinutes: guide?.singleWalkCapMinutes
                    )
                }
            case "pee":
                session.logQuickEvent(type: .pee, dogID: target?.id)
            case "poop":
                session.logQuickEvent(type: .poop, dogID: target?.id)
            default:
                break
            }
            return
        }

        do {
            pendingImportPreview = try TransferImportExportService.parseImportFile(url: url, context: container.mainContext)
        } catch {
            openURLError = error.localizedDescription
        }
    }
}
