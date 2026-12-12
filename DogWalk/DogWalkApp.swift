import SwiftUI

@main
struct DogWalkApp: App {
    @StateObject private var health = HealthKitService()
    @StateObject private var store = WalkTagStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(health)
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}
