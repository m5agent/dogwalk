import ActivityKit
import CoreLocation
import DogWalkCore
import Foundation
import HealthKit
import Observation
import SwiftData
import UIKit
import WatchConnectivity
import WidgetKit

@MainActor
@Observable
final class WalkSessionManager: NSObject {
    static let shared = WalkSessionManager()

    // 当前活动状态（手机独立模式 或 手表实时镜像）
    var isRecording = false
    var isPaused = false
    var activeWalkID: UUID?
    var activeStartDate: Date?
    var activeElapsedSeconds: Int = 0
    var activeDistanceMeters: Double = 0
    var activeSource: WalkSource = .phone
    var activeDogIDs: [UUID] = []
    var activeDogName: String = "狗狗"
    var activePuppyCapMinutes: Int?
    var activePoints: [RoutePoint] = []
    var activeEvents: [WalkEventDTO] = []
    var activeAverageHeartRate: Double?
    var hasTriggeredPuppyCapAlert = false
    var autoEndSuggestion: AutoEndDetectionReason?
    private var hasPromptedAutoEnd = false

    // 手表连接状态
    var isWatchPaired = false
    var isWatchAppInstalled = false
    var isWatchReachable = false
    var lastWatchSyncMessage: String?

    // 定位授权状态
    var locationAuthStatus: CLAuthorizationStatus = .notDetermined
    var latestLocation: CLLocation?
    var statusBanner: String?

    private let locationManager = CLLocationManager()
    private var timerTask: Task<Void, Never>?
    private var accumulatedActiveSeconds: TimeInterval = 0
    private var segmentResumeDate: Date?
    private var modelContext: ModelContext?
    private var currentActivity: Activity<DogWalkActivityAttributes>?
    private var mirroredWorkoutSession: HKWorkoutSession?

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = 4
        locationManager.activityType = .fitness
        locationManager.pausesLocationUpdatesAutomatically = false
        locationAuthStatus = locationManager.authorizationStatus
    }

    func attach(modelContext: ModelContext) {
        self.modelContext = modelContext
        activateWatchConnectivity()
        HealthKitManager.shared.registerWorkoutMirroringHandler { [weak self] session in
            Task { @MainActor in
                self?.handleMirroredWorkoutSession(session)
            }
        }
        processPendingWidgetCommands()
        refreshWidgetSnapshot()
    }

    func requestLocationPermission() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            break
        }
    }

    /// 捕获当前坐标用于设置“家”的位置。
    func requestSingleLocationForHome(completion: @escaping @MainActor (GeoCoordinate?, String) -> Void) {
        if let loc = latestLocation ?? locationManager.location {
            let coord = GeoCoordinate(latitude: loc.coordinate.latitude, longitude: loc.coordinate.longitude)
            Task {
                let (place, city) = await reverseGeocode(coordinate: coord)
                let label = [city, place].compactMap { $0 }.joined(separator: " · ")
                completion(coord, label.isEmpty ? "当前位置" : label)
            }
        } else {
            requestLocationPermission()
            locationManager.requestLocation()
            completion(nil, "请先允许定位后重试")
        }
    }

    // MARK: - 启动 / 暂停 / 结束遛狗（手机独立模式）

    func startPhoneWalk(dogIDs: [UUID], dogName: String, puppyCapMinutes: Int?) {
        guard !isRecording else { return }

        requestLocationPermission()
        if locationManager.authorizationStatus == .authorizedAlways || locationManager.authorizationStatus == .authorizedWhenInUse {
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.showsBackgroundLocationIndicator = true
            locationManager.startUpdatingLocation()
        }

        let now = Date()
        let walkID = UUID()
        isRecording = true
        isPaused = false
        activeWalkID = walkID
        activeStartDate = now
        activeElapsedSeconds = 0
        activeDistanceMeters = 0
        activeSource = .phone
        activeDogIDs = dogIDs
        activeDogName = dogName
        activePuppyCapMinutes = puppyCapMinutes
        activePoints = []
        activeEvents = []
        activeAverageHeartRate = nil
        hasTriggeredPuppyCapAlert = false
        hasPromptedAutoEnd = false
        autoEndSuggestion = nil
        accumulatedActiveSeconds = 0
        segmentResumeDate = now
        statusBanner = nil

        if let initial = locationManager.location, initial.horizontalAccuracy >= 0, initial.horizontalAccuracy <= 65 {
            appendLocation(initial, startDate: now)
        }

        startTickTimer()
        startLiveActivity()
        pushActiveStateToWatch()
        refreshWidgetSnapshot()
        haptic(.medium)
    }

    func togglePause() {
        guard isRecording else { return }
        if activeSource == .watch, isWatchReachable {
            WCSession.default.sendMessage(["command": "togglePause"], replyHandler: nil, errorHandler: nil)
        }
        if isPaused {
            isPaused = false
            segmentResumeDate = Date()
            if activeSource == .phone {
                locationManager.startUpdatingLocation()
            }
        } else {
            if let resume = segmentResumeDate {
                accumulatedActiveSeconds += Date().timeIntervalSince(resume)
            }
            segmentResumeDate = nil
            isPaused = true
            if activeSource == .phone {
                locationManager.stopUpdatingLocation()
            }
        }
        updateLiveActivity()
        pushActiveStateToWatch()
        haptic(.light)
    }

    @discardableResult
    func finishWalk(note: String? = nil) async -> WalkEntity? {
        guard isRecording, let walkID = activeWalkID, let startDate = activeStartDate else { return nil }

        if activeSource == .watch, isWatchReachable {
            WCSession.default.sendMessage(["command": "endWalk"], replyHandler: nil, errorHandler: nil)
        }

        timerTask?.cancel()
        timerTask = nil
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false

        let endDate = Date()
        if !isPaused, let resume = segmentResumeDate {
            accumulatedActiveSeconds += endDate.timeIntervalSince(resume)
        }
        let finalSeconds = max(1, Int(accumulatedActiveSeconds.rounded()))
        let thinnedPoints = GeoMath.thin(points: activePoints)
        let finalDistance = max(activeDistanceMeters, GeoMath.totalDistanceMeters(points: thinnedPoints))
        let eventsSnapshot = activeEvents
        let dogsSnapshot = activeDogIDs
        let sourceSnapshot = activeSource
        let hrSnapshot = activeAverageHeartRate

        resetActiveState()
        await endLiveActivity()

        guard let context = modelContext else { return nil }

        let defaultWalker = fetchDefaultWalker(context: context)
        let firstCoord = thinnedPoints.first.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
        let (placeName, cityName) = firstCoord != nil ? await reverseGeocode(coordinate: firstCoord!) : (nil, nil)

        var hkWorkoutID: UUID? = nil
        let writeMode = AppSettingsStore.shared.hkWriteMode
        if sourceSnapshot == .phone, writeMode != .localOnly {
            hkWorkoutID = await HealthKitManager.shared.saveWalkToHealthKit(
                walkID: walkID,
                dogIDs: dogsSnapshot,
                startDate: startDate,
                endDate: endDate,
                distanceMeters: finalDistance,
                points: thinnedPoints,
                writeMode: writeMode
            )
        }

        let entity = WalkEntity(
            id: walkID,
            startDate: startDate,
            endDate: endDate,
            activeSeconds: finalSeconds,
            distanceMeters: finalDistance,
            averageHeartRate: hrSnapshot,
            source: sourceSnapshot,
            walkerID: defaultWalker?.id,
            walkerName: defaultWalker?.name ?? "我",
            hkWorkoutID: hkWorkoutID,
            dogIDs: dogsSnapshot,
            placeName: placeName,
            cityName: cityName,
            note: note,
            points: thinnedPoints,
            updatedAt: .now
        )
        context.insert(entity)

        for ev in eventsSnapshot {
            let evEntity = WalkEventEntity(
                id: ev.id,
                walkID: walkID,
                type: ev.type,
                timestamp: ev.timestamp,
                latitude: ev.latitude,
                longitude: ev.longitude,
                stoolScore: ev.stoolScore,
                dogID: ev.dogID ?? dogsSnapshot.first,
                socialItemID: ev.socialItemID,
                reaction: ev.reaction,
                note: ev.note
            )
            context.insert(evEntity)
            if ev.type == .social, let itemID = ev.socialItemID, let dogID = ev.dogID ?? dogsSnapshot.first {
                context.insert(SocialExposureEntity(
                    dogID: dogID,
                    itemID: itemID,
                    date: ev.timestamp,
                    reaction: ev.reaction ?? .calm,
                    walkID: walkID,
                    note: ev.note
                ))
            }
        }

        try? context.save()
        afterDataChanged(context: context)
        haptic(.success)
        return entity
    }

    func discardActiveWalk() async {
        timerTask?.cancel()
        timerTask = nil
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        resetActiveState()
        await endLiveActivity()
        refreshWidgetSnapshot()
    }

    // MARK: - 打点（支持遛狗中打点 + 在家/阳台独立随手记）

    @discardableResult
    func logQuickEvent(
        type: WalkEventType,
        stoolScore: Int? = nil,
        dogID: UUID? = nil,
        socialItemID: UUID? = nil,
        reaction: SocialReaction? = nil,
        note: String? = nil
    ) -> WalkEventDTO {
        let loc = latestLocation ?? locationManager.location
        let resolvedDogID = dogID ?? activeDogIDs.first ?? AppSettingsStore.shared.selectedDogID

        let event = WalkEventDTO(
            walkID: isRecording ? activeWalkID : nil,
            type: type,
            timestamp: .now,
            latitude: loc?.coordinate.latitude,
            longitude: loc?.coordinate.longitude,
            stoolScore: stoolScore,
            dogID: resolvedDogID,
            socialItemID: socialItemID,
            reaction: reaction,
            note: note
        )

        if isRecording {
            activeEvents.append(event)
            updateLiveActivity()
            if activeSource == .watch, isWatchReachable {
                var msg: [String: Any] = ["command": "logEvent", "type": type.rawValue]
                if let stoolScore { msg["stoolScore"] = stoolScore }
                WCSession.default.sendMessage(msg, replyHandler: nil, errorHandler: nil)
            }
        } else if let context = modelContext {
            context.insert(WalkEventEntity(
                id: event.id,
                walkID: nil,
                type: event.type,
                timestamp: event.timestamp,
                latitude: event.latitude,
                longitude: event.longitude,
                stoolScore: event.stoolScore,
                dogID: resolvedDogID,
                socialItemID: socialItemID,
                reaction: reaction,
                note: note
            ))
            if type == .social, let socialItemID, let resolvedDogID {
                context.insert(SocialExposureEntity(
                    dogID: resolvedDogID,
                    itemID: socialItemID,
                    date: event.timestamp,
                    reaction: reaction ?? .calm,
                    walkID: nil,
                    note: note
                ))
            }
            try? context.save()
            afterDataChanged(context: context)
        }

        haptic(.success)
        statusBanner = "已记录：\(type.displayName)\(stoolScore.map { "（\($0)分）" } ?? "")"
        return event
    }

    // MARK: - 控制中心 / 锁屏小组件投递的待执行命令

    func processPendingWidgetCommands() {
        let commands = PendingWalkCommand.dequeueAll()
        guard !commands.isEmpty, let context = modelContext else { return }

        let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
        let targetDog = dogs.first { $0.id == AppSettingsStore.shared.selectedDogID } ?? dogs.first

        for cmd in commands {
            switch cmd.action {
            case .startWalk:
                if !isRecording, let dog = targetDog {
                    let guide = ExerciseGoalEngine.guidance(for: dog.toDTO())
                    startPhoneWalk(dogIDs: [dog.id], dogName: dog.name, puppyCapMinutes: guide.singleWalkCapMinutes)
                }
            case .togglePause:
                togglePause()
            case .endWalk:
                Task { _ = await finishWalk() }
            case .logPee:
                logQuickEvent(type: .pee, dogID: cmd.dogID ?? targetDog?.id, note: cmd.note)
            case .logPoop:
                logQuickEvent(type: .poop, stoolScore: cmd.stoolScore, dogID: cmd.dogID ?? targetDog?.id, note: cmd.note)
            }
        }
    }

    // MARK: - 同步快照给小组件 + 重新安排本地提醒 + Agent 目录同步

    func afterDataChanged(context: ModelContext) {
        refreshWidgetSnapshot(context: context)
        AgentExportService.shared.syncNow(context: context, settings: AppSettingsStore.shared)
        Task {
            let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
            let dog = dogs.first { $0.id == AppSettingsStore.shared.selectedDogID } ?? dogs.first
            let startOfDay = ChineseFormat.calendar.startOfDay(for: .now)
            let walks = (try? context.fetch(FetchDescriptor<WalkEntity>())) ?? []
            let walkedToday = walks.contains { $0.startDate >= startOfDay }
            let poops = (try? context.fetch(FetchDescriptor<WalkEventEntity>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)]))) ?? []
            let lastPoop = poops.first { $0.type == .poop }?.timestamp
            await ReminderService.shared.rescheduleAll(
                settings: AppSettingsStore.shared,
                dogName: dog?.name ?? "狗狗",
                walkedToday: walkedToday,
                lastPoopDate: lastPoop
            )
        }
    }

    func refreshWidgetSnapshot(context overrideContext: ModelContext? = nil) {
        let context = overrideContext ?? modelContext
        let dogs = (try? context?.fetch(FetchDescriptor<DogEntity>())) ?? []
        let activeDog = dogs.first { $0.id == AppSettingsStore.shared.selectedDogID } ?? dogs.first
        let guide = activeDog.map { ExerciseGoalEngine.guidance(for: $0.toDTO()) }

        let startOfDay = ChineseFormat.calendar.startOfDay(for: .now)
        let walks = (try? context?.fetch(FetchDescriptor<WalkEntity>())) ?? []
        let todayWalks = walks.filter { $0.startDate >= startOfDay }
        let events = (try? context?.fetch(FetchDescriptor<WalkEventEntity>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)]))) ?? []

        let snapshot = WidgetWalkSnapshot(
            dogName: activeDog?.name ?? "狗狗",
            isPuppyMode: guide?.isPuppyProtectionMode ?? false,
            singleWalkCapMinutes: guide?.singleWalkCapMinutes,
            dailyGoalMinutes: guide?.dailyGoalMinutes ?? 60,
            todayWalkCount: todayWalks.count,
            todayActiveSeconds: todayWalks.reduce(0) { $0 + $1.activeSeconds },
            lastPoopDate: events.first { $0.type == .poop }?.timestamp,
            lastPeeDate: events.first { $0.type == .pee }?.timestamp,
            isWalkingNow: isRecording,
            currentWalkStartDate: activeStartDate,
            currentWalkDistanceMeters: activeDistanceMeters,
            updatedAt: .now
        )
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - 内部计时、Live Activity 与地理编码

    private func startTickTimer() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isRecording else { break }
                if !self.isPaused, let resume = self.segmentResumeDate {
                    self.activeElapsedSeconds = Int((self.accumulatedActiveSeconds + Date().timeIntervalSince(resume)).rounded())
                    self.checkPuppyCapAlertIfNeeded()
                    if self.activeElapsedSeconds % 60 == 0 {
                        self.checkAutoEndGuardIfNeeded()
                    }
                    if self.activeElapsedSeconds % 5 == 0 {
                        self.updateLiveActivity()
                    }
                }
            }
        }
    }

    private func checkPuppyCapAlertIfNeeded() {
        guard AppSettingsStore.shared.puppyCapAlertEnabled,
              !hasTriggeredPuppyCapAlert,
              let cap = activePuppyCapMinutes else { return }
        if case .exceeded = ExerciseGoalEngine.evaluateSessionCap(activeSeconds: activeElapsedSeconds, singleWalkCapMinutes: cap) {
            hasTriggeredPuppyCapAlert = true
            haptic(.warning)
            statusBanner = "已达 \(activeDogName) 幼犬单次建议上限（\(cap) 分钟），注意适时返程休息。"
            Task {
                await ReminderService.shared.sendPuppyCapReachedNotification(dogName: activeDogName, capMinutes: cap)
            }
        }
    }

    private func checkAutoEndGuardIfNeeded() {
        guard AppSettingsStore.shared.autoEndGuardEnabled,
              !hasPromptedAutoEnd,
              activeSource == .phone else { return }
        if let reason = AutoEndDetector.evaluate(
            points: activePoints,
            currentElapsedSeconds: activeElapsedSeconds,
            homeCenter: AppSettingsStore.shared.homeCoordinate
        ) {
            hasPromptedAutoEnd = true
            autoEndSuggestion = reason
            haptic(.warning)
            Task {
                await ReminderService.shared.sendAutoEndSuggestionNotification(reason: reason)
            }
        }
    }

    private func appendLocation(_ location: CLLocation, startDate: Date) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 65 else { return }
        latestLocation = location
        let offset = max(0, location.timestamp.timeIntervalSince(startDate))
        let newPoint = RoutePoint(
            timestampOffsetSeconds: offset,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            horizontalAccuracy: location.horizontalAccuracy,
            altitude: location.altitude
        )
        if let prev = activePoints.last {
            let seg = GeoMath.distanceMeters(
                from: GeoCoordinate(latitude: prev.latitude, longitude: prev.longitude),
                to: GeoCoordinate(latitude: newPoint.latitude, longitude: newPoint.longitude)
            )
            if seg >= 2.5 && seg <= 200 {
                activeDistanceMeters += seg
                activePoints.append(newPoint)
            }
        } else {
            activePoints.append(newPoint)
        }
    }

    private func resetActiveState() {
        isRecording = false
        isPaused = false
        activeWalkID = nil
        activeStartDate = nil
        activeElapsedSeconds = 0
        activeDistanceMeters = 0
        activePoints = []
        activeEvents = []
        activeAverageHeartRate = nil
        hasTriggeredPuppyCapAlert = false
        hasPromptedAutoEnd = false
        autoEndSuggestion = nil
        accumulatedActiveSeconds = 0
        segmentResumeDate = nil
    }

    private func startLiveActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let walkID = activeWalkID,
              let startDate = activeStartDate else { return }
        let attributes = DogWalkActivityAttributes(
            walkID: walkID,
            dogName: activeDogName,
            startDate: startDate,
            puppyCapMinutes: activePuppyCapMinutes
        )
        let state = makeActivityState()
        currentActivity = try? Activity.request(
            attributes: attributes,
            content: .init(state: state, staleDate: nil),
            pushType: nil
        )
    }

    private func updateLiveActivity() {
        guard let currentActivity else { return }
        let state = makeActivityState()
        Task {
            await currentActivity.update(.init(state: state, staleDate: nil))
        }
    }

    private func endLiveActivity() async {
        guard let currentActivity else { return }
        let state = makeActivityState()
        await currentActivity.end(.init(state: state, staleDate: nil), dismissalPolicy: .immediate)
        self.currentActivity = nil
    }

    private func makeActivityState() -> DogWalkActivityAttributes.ContentState {
        let overCap: Bool
        if let cap = activePuppyCapMinutes {
            overCap = activeElapsedSeconds >= cap * 60
        } else {
            overCap = false
        }
        return DogWalkActivityAttributes.ContentState(
            elapsedSeconds: activeElapsedSeconds,
            distanceMeters: activeDistanceMeters,
            isPaused: isPaused,
            peeCount: activeEvents.filter { $0.type == .pee }.count,
            poopCount: activeEvents.filter { $0.type == .poop }.count,
            isOverPuppyCap: overCap,
            sourceLabel: activeSource == .watch ? "Apple Watch" : "iPhone"
        )
    }

    private func reverseGeocode(coordinate: GeoCoordinate) async -> (place: String?, city: String?) {
        let geocoder = CLGeocoder()
        let loc = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemarks = try? await geocoder.reverseGeocodeLocation(loc, preferredLocale: ChineseFormat.locale),
              let first = placemarks.first else {
            return (nil, nil)
        }
        let place = first.areasOfInterest?.first ?? first.name ?? first.thoroughfare ?? first.subLocality
        let city = first.locality ?? first.administrativeArea
        return (place, city)
    }

    private func fetchDefaultWalker(context: ModelContext) -> WalkerEntity? {
        let walkers = (try? context.fetch(FetchDescriptor<WalkerEntity>())) ?? []
        return walkers.first { $0.isMe } ?? walkers.first
    }

    private func handleMirroredWorkoutSession(_ session: HKWorkoutSession) {
        mirroredWorkoutSession = session
        if !isRecording {
            activeSource = .watch
            activeStartDate = session.startDate ?? .now
            activeWalkID = UUID()
            isRecording = true
            isPaused = false
            startLiveActivity()
        }
    }

    private func activateWatchConnectivity() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func syncDogsCatalogToWatch() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let context = modelContext else { return }
        let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
        let payload = dogs.map { dog -> [String: Any] in
            let guide = ExerciseGoalEngine.guidance(for: dog.toDTO())
            return [
                "id": dog.id.uuidString,
                "name": dog.name,
                "puppyCapMinutes": guide.singleWalkCapMinutes ?? 0,
                "dailyGoalMinutes": guide.dailyGoalMinutes
            ]
        }
        var ctx: [String: Any] = [
            "dogs": payload,
            "selectedDogID": AppSettingsStore.shared.selectedDogIDString,
            "hkWriteMode": AppSettingsStore.shared.hkWriteMode.rawValue
        ]
        if let layoutData = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(AppSettingsStore.shared.uiLayout.watchLayout) {
            ctx["watchLayoutJSON"] = layoutData
        }
        if let home = AppSettingsStore.shared.homeCoordinate {
            ctx["homeLat"] = home.latitude
            ctx["homeLon"] = home.longitude
        }
        try? WCSession.default.updateApplicationContext(ctx)
    }

    private func pushActiveStateToWatch() {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        WCSession.default.sendMessage([
            "state": isRecording ? (isPaused ? "paused" : "recording") : "idle",
            "elapsedSeconds": activeElapsedSeconds,
            "distanceMeters": activeDistanceMeters
        ], replyHandler: nil, errorHandler: nil)
    }

    private func haptic(_ style: HapticStyle) {
        switch style {
        case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .medium: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }

    private enum HapticStyle {
        case light, medium, success, warning
    }
}

extension WalkSessionManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.locationAuthStatus = status
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor in
            self.latestLocation = latest
            if self.isRecording, !self.isPaused, self.activeSource == .phone, let startDate = self.activeStartDate {
                for loc in locations {
                    self.appendLocation(loc, startDate: startDate)
                }
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.statusBanner = "定位暂不可用：\(error.localizedDescription)"
        }
    }
}

extension WalkSessionManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor in
            self.isWatchPaired = paired
            self.isWatchAppInstalled = installed
            self.isWatchReachable = reachable
            self.syncDogsCatalogToWatch()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isWatchReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let stateStr = message["watchState"] as? String
        let elapsed = message["elapsedSeconds"] as? Int
        let dist = message["distanceMeters"] as? Double
        let dogName = message["dogName"] as? String
        let peeCount = message["peeCount"] as? Int
        let poopCount = message["poopCount"] as? Int
        let capMinutes = message["puppyCapMinutes"] as? Int

        Task { @MainActor in
            if stateStr == "recording" || stateStr == "paused" {
                self.isRecording = true
                self.isPaused = (stateStr == "paused")
                self.activeSource = .watch
                if let dogName { self.activeDogName = dogName }
                if let elapsed { self.activeElapsedSeconds = elapsed }
                if let dist { self.activeDistanceMeters = dist }
                if let capMinutes, capMinutes > 0 { self.activePuppyCapMinutes = capMinutes }
                if self.activeStartDate == nil {
                    self.activeStartDate = Date().addingTimeInterval(TimeInterval(-(elapsed ?? 0)))
                }
                if self.activeWalkID == nil { self.activeWalkID = UUID() }
                if self.currentActivity == nil { self.startLiveActivity() }
                if let peeCount, let poopCount {
                    // 用计数驱动锁屏灵动岛实时展示
                    if let currentActivity = self.currentActivity {
                        let content = DogWalkActivityAttributes.ContentState(
                            elapsedSeconds: self.activeElapsedSeconds,
                            distanceMeters: self.activeDistanceMeters,
                            isPaused: self.isPaused,
                            peeCount: peeCount,
                            poopCount: poopCount,
                            isOverPuppyCap: self.activePuppyCapMinutes.map { self.activeElapsedSeconds >= $0 * 60 } ?? false,
                            sourceLabel: "Apple Watch"
                        )
                        await currentActivity.update(.init(state: content, staleDate: nil))
                    }
                }
            } else if stateStr == "ended" {
                self.resetActiveState()
                await self.endLiveActivity()
            }
        }
    }

    /// 接收 Apple Watch 结束后通过 transferFile 传来的完整遛狗记录包（含轨迹与事件）。
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let data = try? Data(contentsOf: file.fileURL) else { return }
        Task { @MainActor in
            guard let context = self.modelContext else { return }
            do {
                let envelope = try DogWalkJSON.makeDecoder().decode(DogWalkTransferEnvelope.self, from: data)
                let defaultWalker = self.fetchDefaultWalker(context: context)
                let count = TransferImportExportService.commitImport(
                    envelope: envelope,
                    overrideDogIDs: nil,
                    overrideWalker: defaultWalker,
                    context: context
                )
                // 对刚同步进来的手表轨迹补充逆地理编码地点名
                for walkDTO in envelope.walks {
                    let walkID = walkDTO.id
                    let desc = FetchDescriptor<WalkEntity>(predicate: #Predicate { $0.id == walkID })
                    if let entity = try? context.fetch(desc).first,
                       entity.placeName == nil,
                       let first = entity.routePoints.first {
                        let (place, city) = await self.reverseGeocode(coordinate: GeoCoordinate(latitude: first.latitude, longitude: first.longitude))
                        entity.placeName = place
                        entity.cityName = city
                        try? context.save()
                    }
                }
                self.lastWatchSyncMessage = count > 0 ? "已从 Apple Watch 同步 \(count) 条遛狗记录" : "手表记录已去重同步"
                self.afterDataChanged(context: context)
            } catch {
                self.lastWatchSyncMessage = "解析手表记录失败：\(error.localizedDescription)"
            }
        }
    }
}
