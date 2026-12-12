import HealthKit
import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var health: HealthKitService
    @EnvironmentObject private var store: WalkTagStore

    private var tagged: [HKWorkout] {
        health.workouts.filter { store.isTagged($0.uuid) }
    }

    private var totalDuration: TimeInterval {
        tagged.reduce(0) { $0 + $1.duration }
    }

    private var totalDistance: Double {
        tagged.compactMap { health.distanceMeters(for: $0) }.reduce(0, +)
    }

    private var totalEnergy: Double {
        tagged.compactMap { health.activeEnergyKilocalories(for: $0) }.reduce(0, +)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LazyVGrid(
                        columns: [GridItem(.flexible()), GridItem(.flexible())],
                        spacing: 12
                    ) {
                        metric("次数", "\(tagged.count)", systemImage: "pawprint")
                        metric("总时长", Format.duration(totalDuration), systemImage: "clock")
                        metric("总距离", Format.distance(totalDistance), systemImage: "figure.walk")
                        metric("总热量", Format.energy(totalEnergy), systemImage: "flame")
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                Section("按狗") {
                    ForEach(store.dogs) { dog in
                        HStack {
                            Text(dog.name)
                            Spacer()
                            Text("\(count(for: dog)) 次")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Text("统计范围：最近 365 天、本机健康 App 里的步行训练。多狗同行时，每次只计一次。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("统计")
            .task {
                await health.loadRecentWalks(days: 365)
            }
        }
    }

    private func metric(_ title: String, _ value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold))
                .minimumScaleFactor(0.7)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func count(for dog: Dog) -> Int {
        store.tags.filter { $0.dogIDs.contains(dog.id) }.count
    }
}
