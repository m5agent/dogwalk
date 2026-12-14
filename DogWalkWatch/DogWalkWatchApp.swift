import DogWalkCore
import SwiftUI

@main
struct DogWalkWatchApp: App {
    @State private var manager = WatchWorkoutManager.shared

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(\.locale, ChineseFormat.locale)
                .environment(manager)
        }
    }
}
