import CoreLocation
import DogWalkCore
import Foundation
import HealthKit
import Observation
import WatchConnectivity
import WatchKit
import WidgetKit

struct WatchDogSummary: Identifiable, Hashable, Codable {
    let id: UUID
    let name: String
    let puppyCapMinutes: Int
    let dailyGoalMinutes: Int
}

@MainActor
@Observable
final class WatchWorkoutManager: NSObject {
    static let shared = WatchWorkoutManager()

    var dogs: [WatchDogSummary] = [
        WatchDogSummary(id: UUID(), name: "我的狗狗", puppyCapMinutes: 0, dailyGoalMinutes: 60)
    ]
    var selectedDogIndex: Int = 0

    // 由 iPhone / Agent 声明式布局驱动的手表配置
    var watchLayout: WatchLayoutSpec = WatchLayoutSpec()
    var workoutWriteMode: HealthKitWorkoutWriteMode = .otherProtectVO2
    var homeCoordinate: GeoCoordinate?

    var isRecording = false
    var isPaused = false
    var elapsedSeconds: Int = 0
    var distanceMeters: Double = 0
    var heartRateBPM: Double = 0
    var events: [WalkEventDTO] = []
    var routePointCount: Int = 0
    var pendingTransferCount: Int = 0
    var isPhoneReachable = false
    var hasAlertedPuppyCap = false
    var autoEndSuggestion: AutoEndDetectionReason?
    var statusToast: String?

    private let healthStore = HKHealthStore()
    private let locationManager = CLLocationManager()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?

    private var activeWalkID: UUID?
    private var startDate: Date?
    private var collectedPoints: [RoutePoint] = []
    private var latestLocation: CLLocation?
    private var timerTask: Task<Void, Never>?
    private var accumulatedSeconds: TimeInterval = 0
    private var resumeDate: Date?
    private var hasPromptedAutoEnd = false

    var selectedDog: WatchDogSummary {
        dogs.indices.contains(selectedDogIndex) ? dogs[selectedDogIndex] : dogs[0]
    }

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.activityType = .fitness
        locationManager.distanceFilter = 4
        loadCachedWatchConfig()
        activateConnectivity()
        flushPendingTransfers()
    }

    func requestPermissions() async {
        locationManager.requestWhenInUseAuthorization()
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let share: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.distanceWalkingRunning)
        ]
        let read: Set<HKObjectType> = [
            HKQuantityType(.heartRate),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.activeEnergyBurned)
        ]
        try? await healthStore.requestAuthorization(toShare: share, read: read)
    }

    func startWalk() async {
        guard !isRecording else { return }
        await requestPermissions()

        let now = Date()
        let walkID = UUID()
        activeWalkID = walkID
        startDate = now
        elapsedSeconds = 0
        distanceMeters = 0
        heartRateBPM = 0
        events = []
        collectedPoints = []
        routePointCount = 0
        hasAlertedPuppyCap = false
        hasPromptedAutoEnd = false
        autoEndSuggestion = nil
        accumulatedSeconds = 0
        resumeDate = now
        isRecording = true
        isPaused = false

        // 护 VO2 Max：默认使用 .other 写入 Apple 健康，照常闭合圆环但不拉低主人步行有氧适能。
        if workoutWriteMode != .localOnly, HKHealthStore.isHealthDataAvailable() {
            let config = HKWorkoutConfiguration()
            config.activityType = (workoutWriteMode == .outdoorWalking) ? .walking : .other
            config.locationType = .outdoor
            do {
                let workoutSession = try HKWorkoutSession(healthStore: healthStore, configuration: config)
                let workoutBuilder = workoutSession.associatedWorkoutBuilder()
                workoutBuilder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
                workoutSession.delegate = self
                workoutBuilder.delegate = self

                self.session = workoutSession
                self.builder = workoutBuilder
                self.routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: .local())

                workoutSession.startActivity(with: now)
                try await workoutBuilder.beginCollection(at: now)
                try? await workoutSession.startMirroringToCompanionDevice()
            } catch {
                statusToast = "体能会话未就绪，已切换纯定位记录"
            }
        }

        locationManager.startUpdatingLocation()
        startTicker()
        WKInterfaceDevice.current().play(.start)
        updateComplicationSnapshot(isWalking: true)
        sendLiveStateToPhone(state: "recording")
    }

    func togglePause() {
        guard isRecording else { return }
        if isPaused {
            isPaused = false
            resumeDate = Date()
            session?.resume()
            locationManager.startUpdatingLocation()
            WKInterfaceDevice.current().play(.start)
            sendLiveStateToPhone(state: "recording")
        } else {
            if let r = resumeDate {
                accumulatedSeconds += Date().timeIntervalSince(r)
            }
            resumeDate = nil
            isPaused = true
            session?.pause()
            locationManager.stopUpdatingLocation()
            WKInterfaceDevice.current().play(.stop)
            sendLiveStateToPhone(state: "paused")
        }
    }

    func logEvent(type: WalkEventType, stoolScore: Int? = nil, socialTitle: String? = nil, note: String? = nil) {
        let loc = latestLocation ?? locationManager.location
        let socialItemID = socialTitle.flatMap { title in
            SocializationCatalog.builtinItems.first { $0.title == title }?.id
        }
        let ev = WalkEventDTO(
            walkID: activeWalkID,
            type: type,
            timestamp: .now,
            latitude: loc?.coordinate.latitude,
            longitude: loc?.coordinate.longitude,
            stoolScore: stoolScore,
            dogID: selectedDog.id,
            socialItemID: socialItemID,
            reaction: type == .social ? .calm : nil,
            note: note ?? socialTitle
        )
        events.append(ev)
        WKInterfaceDevice.current().play(.success)
        statusToast = "已记：\(note ?? socialTitle ?? type.displayName)"
        sendLiveStateToPhone(state: isPaused ? "paused" : "recording")
    }

    func endWalk() async {
        guard isRecording, let walkID = activeWalkID, let startDate = startDate else { return }
        timerTask?.cancel()
        timerTask = nil
        locationManager.stopUpdatingLocation()

        let endDate = Date()
        if !isPaused, let r = resumeDate {
            accumulatedSeconds += endDate.timeIntervalSince(r)
        }
        let finalSeconds = max(1, Int(accumulatedSeconds.rounded()))
        let thinned = GeoMath.thin(points: collectedPoints)
        let finalDistance = max(distanceMeters, GeoMath.totalDistanceMeters(points: thinned))
        let avgHR = heartRateBPM > 0 ? heartRateBPM : nil
        let eventsCopy = events
        let dog = selectedDog

        var hkID: UUID? = nil
        if workoutWriteMode != .localOnly, let session, let builder {
            session.end()
            let metadata: [String: Any] = [
                DogWalkSchema.workoutWalkIDMetadataKey: walkID.uuidString,
                DogWalkSchema.workoutDogIDsMetadataKey: dog.id.uuidString,
                HKMetadataKeyIndoorWorkout: false
            ]
            try? await builder.addMetadata(metadata)
            try? await builder.endCollection(at: endDate)
            if let finishedWorkout = try? await builder.finishWorkout() {
                hkID = finishedWorkout.uuid
                if let routeBuilder, !thinned.isEmpty {
                    try? await routeBuilder.finishRoute(with: finishedWorkout, metadata: metadata)
                }
            }
        }

        self.session = nil
        self.builder = nil
        self.routeBuilder = nil
        isRecording = false
        isPaused = false
        activeWalkID = nil
        self.startDate = nil
        autoEndSuggestion = nil

        let dto = WalkRecordDTO(
            id: walkID,
            startDate: startDate,
            endDate: endDate,
            activeSeconds: finalSeconds,
            distanceMeters: finalDistance,
            averageHeartRate: avgHR,
            source: .watch,
            walkerName: "我",
            hkWorkoutID: hkID,
            dogIDs: [dog.id],
            events: eventsCopy,
            points: thinned
        )
        let envelope = DogWalkTransferEnvelope(walks: [dto])
        enqueueTransferToPhone(envelope: envelope, walkID: walkID)

        WKInterfaceDevice.current().play(.success)
        updateComplicationSnapshot(isWalking: false, addedSeconds: finalSeconds, lastEvents: eventsCopy)
        sendLiveStateToPhone(state: "ended")
        statusToast = "已保存并排队传回 iPhone"
    }

    // MARK: - 离线待传队列、本地配置缓存与表盘快照

    private var pendingDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("WatchPending", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func enqueueTransferToPhone(envelope: DogWalkTransferEnvelope, walkID: UUID) {
        let fileURL = pendingDirectory.appendingPathComponent("\(walkID.uuidString).dogwalk")
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(envelope) {
            try? data.write(to: fileURL, options: .atomic)
        }
        flushPendingTransfers()
    }

    func flushPendingTransfers() {
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingDirectory, includingPropertiesForKeys: nil)) ?? []
        let packages = files.filter { $0.pathExtension == "dogwalk" }
        pendingTransferCount = packages.count
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        for file in packages {
            WCSession.default.transferFile(file, metadata: ["walkFile": file.lastPathComponent])
        }
    }

    private func updateComplicationSnapshot(isWalking: Bool, addedSeconds: Int = 0, lastEvents: [WalkEventDTO] = []) {
        var snap = WidgetWalkSnapshot.load()
        snap.dogName = selectedDog.name
        snap.dailyGoalMinutes = max(1, selectedDog.dailyGoalMinutes)
        snap.singleWalkCapMinutes = selectedDog.puppyCapMinutes > 0 ? selectedDog.puppyCapMinutes : nil
        snap.isWalkingNow = isWalking
        snap.currentWalkStartDate = startDate
        snap.currentWalkDistanceMeters = distanceMeters
        if addedSeconds > 0 {
            if !ChineseFormat.calendar.isDateInToday(snap.updatedAt) {
                snap.todayWalkCount = 0
                snap.todayActiveSeconds = 0
            }
            snap.todayWalkCount += 1
            snap.todayActiveSeconds += addedSeconds
        }
        if let poop = lastEvents.last(where: { $0.type == .poop }) {
            snap.lastPoopDate = poop.timestamp
        }
        if let pee = lastEvents.last(where: { $0.type == .pee }) {
            snap.lastPeeDate = pee.timestamp
        }
        snap.updatedAt = .now
        snap.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func saveCachedWatchConfig() {
        let defaults = UserDefaults(suiteName: DogWalkSchema.appGroupID) ?? .standard
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(watchLayout) {
            defaults.set(data, forKey: "watch.cachedLayout.v1")
        }
        defaults.set(workoutWriteMode.rawValue, forKey: "watch.cachedHKMode.v1")
    }

    private func loadCachedWatchConfig() {
        let defaults = UserDefaults(suiteName: DogWalkSchema.appGroupID) ?? .standard
        if let data = defaults.data(forKey: "watch.cachedLayout.v1"),
           let decoded = try? DogWalkJSON.makeDecoder().decode(WatchLayoutSpec.self, from: data) {
            watchLayout = decoded
        }
        if let raw = defaults.string(forKey: "watch.cachedHKMode.v1"),
           let mode = HealthKitWorkoutWriteMode(rawValue: raw) {
            workoutWriteMode = mode
        }
    }

    private func startTicker() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.isRecording else { break }
                if !self.isPaused, let r = self.resumeDate {
                    self.elapsedSeconds = Int((self.accumulatedSeconds + Date().timeIntervalSince(r)).rounded())
                    self.checkPuppyCap()
                    if self.elapsedSeconds % 60 == 0 {
                        self.checkAutoEndGuard()
                    }
                    if self.elapsedSeconds % 5 == 0 {
                        self.sendLiveStateToPhone(state: "recording")
                    }
                }
            }
        }
    }

    private func checkPuppyCap() {
        guard !hasAlertedPuppyCap, selectedDog.puppyCapMinutes > 0 else { return }
        if elapsedSeconds >= selectedDog.puppyCapMinutes * 60 {
            hasAlertedPuppyCap = true
            WKInterfaceDevice.current().play(.notification)
            statusToast = "已达幼犬上限 \(selectedDog.puppyCapMinutes) 分钟"
        }
    }

    private func checkAutoEndGuard() {
        guard !hasPromptedAutoEnd else { return }
        if let reason = AutoEndDetector.evaluate(
            points: collectedPoints,
            currentElapsedSeconds: elapsedSeconds,
            homeCenter: homeCoordinate
        ) {
            hasPromptedAutoEnd = true
            autoEndSuggestion = reason
            WKInterfaceDevice.current().play(.notification)
        }
    }

    private func activateConnectivity() {
        guard WCSession.isSupported() else { return }
        let wc = WCSession.default
        wc.delegate = self
        wc.activate()
    }

    private func sendLiveStateToPhone(state: String) {
        guard WCSession.isSupported(), WCSession.default.isReachable else { return }
        let msg: [String: Any] = [
            "watchState": state,
            "elapsedSeconds": elapsedSeconds,
            "distanceMeters": distanceMeters,
            "dogName": selectedDog.name,
            "puppyCapMinutes": selectedDog.puppyCapMinutes,
            "peeCount": events.filter { $0.type == .pee }.count,
            "poopCount": events.filter { $0.type == .poop }.count
        ]
        WCSession.default.sendMessage(msg, replyHandler: nil, errorHandler: nil)
    }
}

extension WatchWorkoutManager: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard !locations.isEmpty else { return }
        Task { @MainActor in
            guard let startDate = self.startDate, self.isRecording, !self.isPaused else { return }
            let valid = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 65 }
            guard !valid.isEmpty else { return }
            self.latestLocation = valid.last

            if let routeBuilder = self.routeBuilder {
                try? await routeBuilder.insertRouteData(valid)
            }

            for loc in valid {
                let pt = RoutePoint(
                    timestampOffsetSeconds: max(0, loc.timestamp.timeIntervalSince(startDate)),
                    latitude: loc.coordinate.latitude,
                    longitude: loc.coordinate.longitude,
                    horizontalAccuracy: loc.horizontalAccuracy,
                    altitude: loc.altitude
                )
                if let prev = self.collectedPoints.last {
                    let seg = GeoMath.distanceMeters(
                        from: GeoCoordinate(latitude: prev.latitude, longitude: prev.longitude),
                        to: GeoCoordinate(latitude: pt.latitude, longitude: pt.longitude)
                    )
                    if seg >= 2.5 && seg <= 200 {
                        self.distanceMeters += seg
                        self.collectedPoints.append(pt)
                    }
                } else {
                    self.collectedPoints.append(pt)
                }
            }
            self.routePointCount = self.collectedPoints.count
        }
    }
}

extension WatchWorkoutManager: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState, from fromState: HKWorkoutSessionState, date: Date) {}
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hrType = HKQuantityType(.heartRate)
        if collectedTypes.contains(hrType),
           let stats = workoutBuilder.statistics(for: hrType),
           let bpm = stats.mostRecentQuantity()?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())) {
            Task { @MainActor in
                self.heartRateBPM = bpm
            }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

extension WatchWorkoutManager: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            self.flushPendingTransfers()
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.isPhoneReachable = reachable
            if reachable { self.flushPendingTransfers() }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard error == nil else { return }
        let url = fileTransfer.file.fileURL
        try? FileManager.default.removeItem(at: url)
        Task { @MainActor in
            self.flushPendingTransfers()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let rawDogs = applicationContext["dogs"] as? [[String: Any]]
        let layoutData = applicationContext["watchLayoutJSON"] as? Data
        let hkModeRaw = applicationContext["hkWriteMode"] as? String
        let homeLat = applicationContext["homeLat"] as? Double
        let homeLon = applicationContext["homeLon"] as? Double

        Task { @MainActor in
            if let rawDogs {
                let parsed: [WatchDogSummary] = rawDogs.compactMap { dict in
                    guard let idStr = dict["id"] as? String,
                          let id = UUID(uuidString: idStr),
                          let name = dict["name"] as? String else { return nil }
                    return WatchDogSummary(
                        id: id,
                        name: name,
                        puppyCapMinutes: dict["puppyCapMinutes"] as? Int ?? 0,
                        dailyGoalMinutes: dict["dailyGoalMinutes"] as? Int ?? 60
                    )
                }
                if !parsed.isEmpty {
                    self.dogs = parsed
                    if self.selectedDogIndex >= parsed.count { self.selectedDogIndex = 0 }
                }
            }
            if let layoutData,
               let decoded = try? DogWalkJSON.makeDecoder().decode(WatchLayoutSpec.self, from: layoutData) {
                self.watchLayout = decoded
            }
            if let hkModeRaw, let mode = HealthKitWorkoutWriteMode(rawValue: hkModeRaw) {
                self.workoutWriteMode = mode
            }
            if let homeLat, let homeLon {
                self.homeCoordinate = GeoCoordinate(latitude: homeLat, longitude: homeLon)
            }
            self.saveCachedWatchConfig()
            self.updateComplicationSnapshot(isWalking: self.isRecording)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let cmd = message["command"] as? String
        let evTypeRaw = message["type"] as? String
        let stool = message["stoolScore"] as? Int
        Task { @MainActor in
            switch cmd {
            case "togglePause":
                self.togglePause()
            case "endWalk":
                await self.endWalk()
            case "logEvent":
                if let raw = evTypeRaw, let type = WalkEventType(rawValue: raw) {
                    self.logEvent(type: type, stoolScore: stool)
                }
            default:
                break
            }
        }
    }
}
