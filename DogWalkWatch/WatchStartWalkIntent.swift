import AppIntents
import DogWalkCore
import Foundation

enum WatchDogWalkStyle: String, AppEnum {
    case outdoorWalk

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "遛狗模式"
    static let caseDisplayRepresentations: [WatchDogWalkStyle: DisplayRepresentation] = [
        .outdoorWalk: DisplayRepresentation(title: "户外遛狗", image: .init(systemName: "figure.walk"))
    ]
}

/// 支持 Apple Watch Ultra 操作按钮（Action Button）一键开启遛狗。
struct WatchStartDogWalkIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "开始遛狗"
    static let description = IntentDescription("通过 Apple Watch Ultra 操作按钮一键开始记录遛狗轨迹。")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "运动样式")
    var workoutStyle: WatchDogWalkStyle

    static var suggestedWorkouts: [WatchStartDogWalkIntent] {
        [WatchStartDogWalkIntent(workoutStyle: .outdoorWalk)]
    }

    init() {
        self.workoutStyle = .outdoorWalk
    }

    init(workoutStyle: WatchDogWalkStyle) {
        self.workoutStyle = workoutStyle
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "带狗去 · 开始遛狗")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await WatchWorkoutManager.shared.startWalk()
        return .result()
    }
}
