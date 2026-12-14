import Foundation

public struct ExistingWalkFingerprint: Sendable {
    public let id: UUID
    public let hkWorkoutID: UUID?
    public let startDate: Date
    public let endDate: Date

    public init(id: UUID, hkWorkoutID: UUID? = nil, startDate: Date, endDate: Date) {
        self.id = id
        self.hkWorkoutID = hkWorkoutID
        self.startDate = startDate
        self.endDate = endDate
    }
}

public enum DuplicateMatch: Equatable, Sendable {
    case exactID(UUID)
    case exactHealthKitID(UUID)
    case timeOverlap(existingID: UUID, overlapRatio: Double)
}

public enum DeduplicationEngine {
    /// 按 UUID、HealthKit UUID 及时间区间重叠率（默认 >= 70%）判定重复。
    public static func findDuplicate(
        for candidate: WalkRecordDTO,
        against existing: [ExistingWalkFingerprint],
        overlapThreshold: Double = 0.7
    ) -> DuplicateMatch? {
        for item in existing {
            if item.id == candidate.id {
                return .exactID(item.id)
            }
            if let hk = candidate.hkWorkoutID, let existingHK = item.hkWorkoutID, hk == existingHK {
                return .exactHealthKitID(item.id)
            }
        }

        let candDuration = max(1, candidate.endDate.timeIntervalSince(candidate.startDate))
        for item in existing {
            let overlapStart = max(candidate.startDate, item.startDate)
            let overlapEnd = min(candidate.endDate, item.endDate)
            let overlap = overlapEnd.timeIntervalSince(overlapStart)
            guard overlap > 0 else { continue }
            let itemDuration = max(1, item.endDate.timeIntervalSince(item.startDate))
            let ratio = overlap / min(candDuration, itemDuration)
            if ratio >= overlapThreshold {
                return .timeOverlap(existingID: item.id, overlapRatio: ratio)
            }
        }
        return nil
    }
}
