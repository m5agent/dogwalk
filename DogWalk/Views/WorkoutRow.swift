import HealthKit
import SwiftUI

struct WorkoutRow: View {
    let workout: HKWorkout

    @EnvironmentObject private var health: HealthKitService

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.dateTime(workout.startDate))
                    .font(.headline)
                Spacer()
                Text(health.sourceName(for: workout))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                Label(Format.duration(workout.duration), systemImage: "clock")

                if let distance = health.distanceMeters(for: workout) {
                    Label(Format.distance(distance), systemImage: "figure.walk")
                }

                if let energy = health.activeEnergyKilocalories(for: workout) {
                    Label(Format.energy(energy), systemImage: "flame")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
