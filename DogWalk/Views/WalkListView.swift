import HealthKit
import SwiftUI

struct WalkListView: View {
    @EnvironmentObject private var health: HealthKitService
    @EnvironmentObject private var store: WalkTagStore

    private var tagged: [HKWorkout] {
        health.workouts.filter { store.isTagged($0.uuid) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if tagged.isEmpty {
                    ContentUnavailableView(
                        "还没有遛狗记录",
                        systemImage: "pawprint",
                        description: Text("去「待标记」把一次步行标成遛狗，这里就会按天出现地图和统计。")
                    )
                } else {
                    List(tagged, id: \.uuid) { workout in
                        NavigationLink {
                            WalkDetailView(workout: workout)
                        } label: {
                            WorkoutRow(workout: workout)
                        }
                    }
                    .refreshable {
                        await health.loadRecentWalks(days: 365)
                    }
                }
            }
            .navigationTitle("遛狗")
            .task {
                await health.loadRecentWalks(days: 365)
            }
        }
    }
}
