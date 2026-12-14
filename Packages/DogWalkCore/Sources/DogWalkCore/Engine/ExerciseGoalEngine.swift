import Foundation

public struct DogAgeInfo: Equatable, Sendable {
    public let totalDays: Int
    public let weeks: Int
    public let months: Int

    public var displayText: String {
        if weeks < 16 {
            return "\(weeks) 周龄"
        } else if months < 24 {
            return "\(months) 月龄"
        } else {
            let years = months / 12
            let remMonths = months % 12
            return remMonths == 0 ? "\(years) 岁" : "\(years) 岁 \(remMonths) 个月"
        }
    }
}

public enum SocializationStage: Equatable, Sendable {
    case goldenWindow(currentWeeks: Int, remainingWeeks: Int)
    case ongoingConsolidation(currentWeeks: Int)
    case unknown

    public var badgeText: String {
        switch self {
        case let .goldenWindow(weeks, remaining):
            return "社会化黄金窗口期（\(weeks) 周龄，剩余约 \(remaining) 周）"
        case .ongoingConsolidation:
            return "日常脱敏与正向巩固期"
        case .unknown:
            return "设置生日以查看社会化窗口期"
        }
    }
}

public struct ExerciseGuidance: Equatable, Sendable {
    public let isPuppyProtectionMode: Bool
    /// 幼犬单次建议上限（分钟）；成犬为 nil。
    public let singleWalkCapMinutes: Int?
    /// 每日建议总时长（分钟）。
    public let dailyGoalMinutes: Int
    /// 每日建议次数参考。
    public let suggestedSessionsPerDay: Int
    public let explanation: String
    public let age: DogAgeInfo?
    public let socializationStage: SocializationStage
}

public enum SessionCapStatus: Equatable, Sendable {
    case normal
    case approaching(remainingSeconds: Int)
    case exceeded(overSeconds: Int)
}

public enum ExerciseGoalEngine {
    public static func ageInfo(birthday: Date?, referenceDate: Date = .now) -> DogAgeInfo? {
        guard let birthday else { return nil }
        let calendar = ChineseFormat.calendar
        let days = max(0, calendar.dateComponents([.day], from: birthday, to: referenceDate).day ?? 0)
        let weeks = days / 7
        let months = max(1, calendar.dateComponents([.month], from: birthday, to: referenceDate).month ?? (days / 30))
        return DogAgeInfo(totalDays: days, weeks: weeks, months: months)
    }

    public static func socializationStage(birthday: Date?, referenceDate: Date = .now) -> SocializationStage {
        guard let age = ageInfo(birthday: birthday, referenceDate: referenceDate) else {
            return .unknown
        }
        if age.weeks <= 16 {
            return .goldenWindow(currentWeeks: age.weeks, remainingWeeks: max(0, 16 - age.weeks))
        }
        return .ongoingConsolidation(currentWeeks: age.weeks)
    }

    public static func guidance(for dog: DogProfileDTO, referenceDate: Date = .now) -> ExerciseGuidance {
        let age = ageInfo(birthday: dog.birthday, referenceDate: referenceDate)
        let stage = socializationStage(birthday: dog.birthday, referenceDate: referenceDate)

        if let age, age.months < dog.energyLevel.puppyProtectionMonths {
            // 经验法则：每月龄 5 分钟 / 次，每天约 2 次；单次下限 10 分钟，且受同品种成犬目标封顶（避免大月龄幼犬反超成犬目标）。
            let adultDaily = dog.energyLevel.defaultAdultDailyMinutes
            let adultHalfCap = max(10, adultDaily / 2)
            let computedCap = min(adultHalfCap, max(10, age.months * 5))
            let cap = dog.customPuppyCapMinutes ?? computedCap
            let computedDaily = min(adultDaily, cap * 2)
            let daily = dog.customDailyGoalMinutes ?? computedDaily
            return ExerciseGuidance(
                isPuppyProtectionMode: true,
                singleWalkCapMinutes: cap,
                dailyGoalMinutes: daily,
                suggestedSessionsPerDay: 2,
                explanation: "幼犬保护模式（\(age.displayText)）：按每月龄 5 分钟且不超过成犬目标参考，建议单次不超过 \(cap) 分钟、每日累计约 \(daily) 分钟，防止关节过载或过度兴奋。",
                age: age,
                socializationStage: stage
            )
        } else {
            let daily = dog.customDailyGoalMinutes ?? dog.energyLevel.defaultAdultDailyMinutes
            return ExerciseGuidance(
                isPuppyProtectionMode: false,
                singleWalkCapMinutes: nil,
                dailyGoalMinutes: daily,
                suggestedSessionsPerDay: 2,
                explanation: "成犬目标模式（\(dog.energyLevel.shortName)）：建议每日累计遛狗约 \(daily) 分钟，可根据体能自行调整。",
                age: age,
                socializationStage: stage
            )
        }
    }

    public static func evaluateSessionCap(activeSeconds: Int, singleWalkCapMinutes: Int?) -> SessionCapStatus {
        guard let capMinutes = singleWalkCapMinutes, capMinutes > 0 else { return .normal }
        let capSeconds = capMinutes * 60
        if activeSeconds >= capSeconds {
            return .exceeded(overSeconds: activeSeconds - capSeconds)
        }
        let warnThreshold = Int(Double(capSeconds) * 0.85)
        if activeSeconds >= warnThreshold {
            return .approaching(remainingSeconds: capSeconds - activeSeconds)
        }
        return .normal
    }
}
