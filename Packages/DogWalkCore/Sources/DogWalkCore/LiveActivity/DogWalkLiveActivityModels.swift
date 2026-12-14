import Foundation

/// App Group 共享的轻量首页/小组件/控制中心快照。
public struct WidgetWalkSnapshot: Codable, Sendable {
    public var dogName: String
    public var isPuppyMode: Bool
    public var singleWalkCapMinutes: Int?
    public var dailyGoalMinutes: Int
    public var todayWalkCount: Int
    public var todayActiveSeconds: Int
    public var lastPoopDate: Date?
    public var lastPeeDate: Date?
    public var isWalkingNow: Bool
    public var currentWalkStartDate: Date?
    public var currentWalkDistanceMeters: Double
    public var updatedAt: Date

    public init(
        dogName: String = "狗狗",
        isPuppyMode: Bool = false,
        singleWalkCapMinutes: Int? = nil,
        dailyGoalMinutes: Int = 60,
        todayWalkCount: Int = 0,
        todayActiveSeconds: Int = 0,
        lastPoopDate: Date? = nil,
        lastPeeDate: Date? = nil,
        isWalkingNow: Bool = false,
        currentWalkStartDate: Date? = nil,
        currentWalkDistanceMeters: Double = 0,
        updatedAt: Date = .now
    ) {
        self.dogName = dogName
        self.isPuppyMode = isPuppyMode
        self.singleWalkCapMinutes = singleWalkCapMinutes
        self.dailyGoalMinutes = dailyGoalMinutes
        self.todayWalkCount = todayWalkCount
        self.todayActiveSeconds = todayActiveSeconds
        self.lastPoopDate = lastPoopDate
        self.lastPeeDate = lastPeeDate
        self.isWalkingNow = isWalkingNow
        self.currentWalkStartDate = currentWalkStartDate
        self.currentWalkDistanceMeters = currentWalkDistanceMeters
        self.updatedAt = updatedAt
    }

    public static let userDefaultsKey = "dogwalk.widget.snapshot.v1"
    public static let pendingCommandKey = "dogwalk.widget.pendingCommand.v1"

    public static func load(from defaults: UserDefaults? = UserDefaults(suiteName: DogWalkSchema.appGroupID)) -> WidgetWalkSnapshot {
        let store = defaults ?? .standard
        guard let data = store.data(forKey: userDefaultsKey),
              let decoded = try? DogWalkJSON.makeDecoder().decode(WidgetWalkSnapshot.self, from: data) else {
            return WidgetWalkSnapshot()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults? = UserDefaults(suiteName: DogWalkSchema.appGroupID)) {
        let store = defaults ?? .standard
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(self) {
            store.set(data, forKey: Self.userDefaultsKey)
        }
    }
}

/// 跨进程控制命令（由控制中心 / 锁屏小组件 / 快捷指令投递给主 App）。
public struct PendingWalkCommand: Codable, Sendable {
    public enum Action: String, Codable, Sendable {
        case startWalk
        case togglePause
        case endWalk
        case logPee
        case logPoop
    }

    public var id: UUID
    public var action: Action
    public var dogID: UUID?
    public var stoolScore: Int?
    public var note: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        action: Action,
        dogID: UUID? = nil,
        stoolScore: Int? = nil,
        note: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.action = action
        self.dogID = dogID
        self.stoolScore = stoolScore
        self.note = note
        self.createdAt = createdAt
    }

    public static func enqueue(_ command: PendingWalkCommand, defaults: UserDefaults? = UserDefaults(suiteName: DogWalkSchema.appGroupID)) {
        let store = defaults ?? .standard
        var existing = dequeueAll(defaults: store, clear: false)
        existing.append(command)
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(existing) {
            store.set(data, forKey: WidgetWalkSnapshot.pendingCommandKey)
        }
    }

    public static func dequeueAll(defaults: UserDefaults? = UserDefaults(suiteName: DogWalkSchema.appGroupID), clear: Bool = true) -> [PendingWalkCommand] {
        let store = defaults ?? .standard
        defer {
            if clear {
                store.removeObject(forKey: WidgetWalkSnapshot.pendingCommandKey)
            }
        }
        guard let data = store.data(forKey: WidgetWalkSnapshot.pendingCommandKey),
              let decoded = try? DogWalkJSON.makeDecoder().decode([PendingWalkCommand].self, from: data) else {
            return []
        }
        return decoded
    }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

public struct DogWalkActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var elapsedSeconds: Int
        public var distanceMeters: Double
        public var isPaused: Bool
        public var peeCount: Int
        public var poopCount: Int
        public var isOverPuppyCap: Bool
        public var sourceLabel: String

        public init(
            elapsedSeconds: Int,
            distanceMeters: Double,
            isPaused: Bool,
            peeCount: Int,
            poopCount: Int,
            isOverPuppyCap: Bool,
            sourceLabel: String
        ) {
            self.elapsedSeconds = elapsedSeconds
            self.distanceMeters = distanceMeters
            self.isPaused = isPaused
            self.peeCount = peeCount
            self.poopCount = poopCount
            self.isOverPuppyCap = isOverPuppyCap
            self.sourceLabel = sourceLabel
        }
    }

    public var walkID: UUID
    public var dogName: String
    public var startDate: Date
    public var puppyCapMinutes: Int?

    public init(walkID: UUID, dogName: String, startDate: Date, puppyCapMinutes: Int?) {
        self.walkID = walkID
        self.dogName = dogName
        self.startDate = startDate
        self.puppyCapMinutes = puppyCapMinutes
    }
}
#endif
