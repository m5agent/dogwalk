import CoreLocation
import DogWalkCore
import Foundation
import HealthKit
import Observation

@MainActor
@Observable
final class HealthKitManager {
    static let shared = HealthKitManager()

    private let store = HKHealthStore()

    var recentWalkingWorkouts: [HKWorkout] = []
    var isLoading = false
    var hasRequestedAuthorization = false
    var lastError: String?

    var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    private var readTypes: Set<HKObjectType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate)
        ]
    }

    private var shareTypes: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceWalkingRunning)
        ]
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else {
            lastError = "当前设备不支持 Apple 健康（HealthKit）。"
            return false
        }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            hasRequestedAuthorization = true
            lastError = nil
            return true
        } catch {
            lastError = "Apple 健康授权失败：\(error.localizedDescription)"
            return false
        }
    }

    /// 注册 Apple Watch 体能训练镜像接收句柄，配合 Apple Watch 实机双端联动。
    func registerWorkoutMirroringHandler(onSessionReceived: @escaping @Sendable (HKWorkoutSession) -> Void) {
        guard isAvailable else { return }
        store.workoutSessionMirroringStartHandler = { session in
            onSessionReceived(session)
        }
    }

    /// 将 iPhone 独立模式录制的遛狗按用户选择的模式写入 Apple 健康（默认 `.other` 护 VO2 Max）。
    func saveWalkToHealthKit(
        walkID: UUID,
        dogIDs: [UUID],
        startDate: Date,
        endDate: Date,
        distanceMeters: Double,
        points: [RoutePoint],
        writeMode: HealthKitWorkoutWriteMode = .otherProtectVO2
    ) async -> UUID? {
        guard isAvailable, writeMode != .localOnly else { return nil }
        let config = HKWorkoutConfiguration()
        config.activityType = (writeMode == .outdoorWalking) ? .walking : .other
        config.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: startDate)
            if distanceMeters > 0 {
                let sample = HKQuantitySample(
                    type: HKQuantityType(.distanceWalkingRunning),
                    quantity: HKQuantity(unit: .meter(), doubleValue: distanceMeters),
                    start: startDate,
                    end: endDate
                )
                try await builder.addSamples([sample])
            }
            let metadata: [String: Any] = [
                DogWalkSchema.workoutWalkIDMetadataKey: walkID.uuidString,
                DogWalkSchema.workoutDogIDsMetadataKey: dogIDs.map(\.uuidString).joined(separator: ","),
                HKMetadataKeyIndoorWorkout: false
            ]
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: endDate)
            guard let workout = try await builder.finishWorkout() else { return nil }

            if points.count > 1 {
                let routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
                let clLocations: [CLLocation] = points.map { p in
                    CLLocation(
                        coordinate: CLLocationCoordinate2D(latitude: p.latitude, longitude: p.longitude),
                        altitude: p.altitude ?? 0,
                        horizontalAccuracy: max(1, p.horizontalAccuracy),
                        verticalAccuracy: 10,
                        timestamp: startDate.addingTimeInterval(p.timestampOffsetSeconds)
                    )
                }
                try await routeBuilder.insertRouteData(clLocations)
                try await routeBuilder.finishRoute(with: workout, metadata: metadata)
            }
            return workout.uuid
        } catch {
            lastError = "写入 Apple 健康失败：\(error.localizedDescription)"
            return nil
        }
    }

    /// 读取最近 N 天的 Apple 健康户外步行记录，用于历史回补导入。
    func loadRecentWalkingWorkouts(days: Int = 30) async {
        guard isAvailable else { return }
        isLoading = true
        defer { isLoading = false }

        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .distantPast
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForWorkouts(with: .walking),
            HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        ])

        do {
            recentWalkingWorkouts = try await fetchWorkouts(predicate: predicate)
            lastError = nil
        } catch {
            lastError = "读取 Apple 健康步行记录失败：\(error.localizedDescription)"
        }
    }

    func convertToWalkDTO(_ workout: HKWorkout, dogIDs: [UUID], walkerID: UUID?, walkerName: String) async -> WalkRecordDTO {
        let coords = (try? await routePoints(for: workout)) ?? []
        let dist = distanceMeters(for: workout) ?? GeoMath.totalDistanceMeters(points: coords)
        let hr = averageHeartRate(for: workout)
        let explicitWalkID = (workout.metadata?[DogWalkSchema.workoutWalkIDMetadataKey] as? String).flatMap(UUID.init(uuidString:))

        return WalkRecordDTO(
            id: explicitWalkID ?? UUID(),
            startDate: workout.startDate,
            endDate: workout.endDate,
            activeSeconds: max(1, Int(workout.duration.rounded())),
            distanceMeters: dist,
            averageHeartRate: hr,
            source: .healthKit,
            walkerID: walkerID,
            walkerName: walkerName,
            hkWorkoutID: workout.uuid,
            dogIDs: dogIDs,
            placeName: nil,
            cityName: nil,
            note: "从 Apple 健康（\(workout.sourceRevision.source.name)）导入",
            events: [],
            points: coords
        )
    }

    func distanceMeters(for workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?
            .sumQuantity()?
            .doubleValue(for: .meter())
    }

    func averageHeartRate(for workout: HKWorkout) -> Double? {
        workout.statistics(for: HKQuantityType(.heartRate))?
            .averageQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
    }

    private func fetchWorkouts(predicate: NSPredicate) async throws -> [HKWorkout] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: HKObjectQueryNoLimit,
                sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]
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

    private func routePoints(for workout: HKWorkout) async throws -> [RoutePoint] {
        let routes = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKWorkoutRoute], Error>) in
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
        guard let route = routes.first else { return [] }

        let locations = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[CLLocation], Error>) in
            var collected: [CLLocation] = []
            var finished = false
            let query = HKWorkoutRouteQuery(route: route) { _, batch, done, error in
                if finished { return }
                if let error {
                    finished = true
                    continuation.resume(throwing: error)
                    return
                }
                if let batch {
                    collected.append(contentsOf: batch)
                }
                if done {
                    finished = true
                    continuation.resume(returning: collected)
                }
            }
            store.execute(query)
        }

        let start = workout.startDate
        return GeoMath.thin(points: locations.map { loc in
            RoutePoint(
                timestampOffsetSeconds: max(0, loc.timestamp.timeIntervalSince(start)),
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude,
                horizontalAccuracy: loc.horizontalAccuracy,
                altitude: loc.altitude
            )
        })
    }
}
