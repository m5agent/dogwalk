import DogWalkCore
import SwiftUI
import WatchKit

final class DogWalkWatchAppDelegate: NSObject, WKApplicationDelegate {
    func handleActiveWorkoutRecovery() {
        Task { @MainActor in
            await WatchWorkoutManager.shared.recoverActiveWorkoutSession()
        }
    }
}

@main
struct DogWalkWatchApp: App {
    @WKApplicationDelegateAdaptor(DogWalkWatchAppDelegate.self) private var appDelegate
    @State private var manager = WatchWorkoutManager.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(\.locale, ChineseFormat.locale)
                .environment(manager)
        }
    }
}
