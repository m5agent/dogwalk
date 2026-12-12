import HealthKit
import SwiftUI

struct InboxView: View {
    @EnvironmentObject private var health: HealthKitService
    @EnvironmentObject private var store: WalkTagStore

    @State private var selected: SelectedWorkout?
    @State private var didLoad = false

    private struct SelectedWorkout: Identifiable {
        let workout: HKWorkout
        var id: UUID { workout.uuid }
    }

    private var pending: [HKWorkout] {
        health.workouts.filter { !store.isTagged($0.uuid) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !didLoad || (health.isLoading && health.workouts.isEmpty) {
                    ProgressView("正在读取最近的步行…")
                } else if health.workouts.isEmpty {
                    ContentUnavailableView {
                        Label("还没有步行记录", systemImage: "figure.walk")
                    } description: {
                        Text("先在 Apple Watch 上用「体能训练 > 户外步行」记录一次，再回来把它标记成遛狗。")
                    } actions: {
                        Button("授权读取健康数据") {
                            Task {
                                await health.requestAuthorization()
                                didLoad = true
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else if pending.isEmpty {
                    ContentUnavailableView(
                        "都标记完了",
                        systemImage: "checkmark.circle",
                        description: Text("最近的步行都已经归到遛狗。")
                    )
                } else {
                    List(pending, id: \.uuid) { workout in
                        Button {
                            selected = SelectedWorkout(workout: workout)
                        } label: {
                            HStack(spacing: 8) {
                                WorkoutRow(workout: workout)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .refreshable {
                        await health.loadRecentWalks()
                    }
                }
            }
            .navigationTitle("待标记")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await health.loadRecentWalks() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(health.isLoading)
                }
            }
            .task {
                await health.loadRecentWalks()
                didLoad = true
            }
            .sheet(item: $selected) { selection in
                TagWalkSheet(workout: selection.workout)
                    .environmentObject(store)
            }
            .alert("读取不到数据？", isPresented: Binding(
                get: { health.errorMessage != nil },
                set: { if !$0 { health.errorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(health.errorMessage ?? "去 健康 App > 共享 > App > 遛狗，确认允许读取训练与路线。")
            }
        }
    }
}
