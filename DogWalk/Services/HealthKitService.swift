import CoreLocation
import Foundation
import HealthKit

@MainActor
final class HealthKitService: ObservableObject {
    @Published private(set) var workouts: [HKWorkout] = []
    @Published private(set) var isLoading = false
    @Published private(set) var hasRequestedAuthorization = false
    @Published var errorMessage: String?

    private let store = HKHealthStore()

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate)
        ]
    }

    func requestAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "此设备不支持健康数据。"
            return
        }

        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                store.requestAuthorization(
                    toShare: Set<HKSampleType>(),
                    read: readTypes
                ) { _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
            hasRequestedAuthorization = true
            await loadRecentWalks()
        } catch {
            errorMessage = "健康数据授权失败：\(error.localizedDescription)"
        }
    }

    func loadRecentWalks(days: Int = 30) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        isLoading = true
        defer { isLoading = false }

        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .distantPast
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .walking),
            HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        ])

        do {
            workouts = try await fetchWorkouts(predicate: predicate)
        } catch {
            errorMessage = "读取训练失败：\(error.localizedDescription)"
        }
    }

    func distanceMeters(for workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?
            .doubleValue(for: .meter())
    }

    func activeEnergyKilocalories(for workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?
            .doubleValue(for: .kilocalorie())
    }

    func averageHeartRate(for workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.heartRate))?
            .averageQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
    }

    func sourceName(for workout: HKWorkout) -> String {
        workout.sourceRevision.source.name
    }

    func route(for workout: HKWorkout) async throws -> [CLLocationCoordinate2D] {
        let routes = try await fetchRouteSamples(for: workout)
        guard let route = routes.first else { return [] }
        return try await fetchLocations(for: route)
    }

    private func fetchWorkouts(predicate: NSPredicate) async throws -> [HKWorkout] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [
                    NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
                ]
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkout]) ?? [])
                }
            }
            store.execute(query)
        }
    }

    private func fetchRouteSamples(for workout: HKWorkout) async throws -> [HKWorkoutRoute] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKSeriesType.workoutRoute(),
                predicate: HKQuery.predicateForObjects(from: workout),
                limit: HKObjectQueryNoLimit,
                sortDescriptors: nil
            ) { _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (samples as? [HKWorkoutRoute]) ?? [])
                }
            }
            store.execute(query)
        }
    }

    private func fetchLocations(for route: HKWorkoutRoute) async throws -> [CLLocationCoordinate2D] {
        final class Box: @unchecked Sendable {
            var coordinates: [CLLocationCoordinate2D] = []
            var didFinish = false
            let continuation: CheckedContinuation<[CLLocationCoordinate2D], Error>

            init(_ continuation: CheckedContinuation<[CLLocationCoordinate2D], Error>) {
                self.continuation = continuation
            }

            func finish(_ result: Result<[CLLocationCoordinate2D], Error>) {
                guard !didFinish else { return }
                didFinish = true
                continuation.resume(with: result)
            }
        }

        return try await withCheckedThrowingContinuation { continuation in
            let box = Box(continuation)
            let query = HKWorkoutRouteQuery(route: route) { _, locations, done, error in
                if let error {
                    box.finish(.failure(error))
                    return
                }
                if let locations {
                    box.coordinates.append(contentsOf: locations.map(\.coordinate))
                }
                if done {
                    box.finish(.success(box.coordinates))
                }
            }
            store.execute(query)
        }
    }
}
