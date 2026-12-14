import Foundation
import Testing
@testable import DogWalkCore

@Suite("DogWalkCore 领域引擎、编解码与安全脱敏测试")
struct DogWalkCoreTests {

    @Test("幼犬保护模式、成犬上限封顶与社会化窗口期计算准确")
    func puppyGuidanceAndCeiling() {
        let cal = ChineseFormat.calendar
        let birthday = cal.date(from: DateComponents(year: 2026, month: 6, day: 1))!
        let ref = cal.date(from: DateComponents(year: 2026, month: 8, day: 9))!

        let puppy = DogProfileDTO(name: "豆包", breed: "边境牧羊犬", birthday: birthday, energyLevel: .high)
        let guide = ExerciseGoalEngine.guidance(for: puppy, referenceDate: ref)

        #expect(guide.isPuppyProtectionMode == true)
        #expect(guide.singleWalkCapMinutes == 10)
        #expect(guide.dailyGoalMinutes == 20)
        if case let .goldenWindow(weeks, remaining) = guide.socializationStage {
            #expect(weeks == 9)
            #expect(remaining == 7)
        } else {
            Issue.record("预期幼犬处于社会化黄金窗口期")
        }

        // 11 月龄低能量犬（法斗，成犬目标 40 分/天）不得反超成犬目标
        let frenchieBirth = cal.date(from: DateComponents(year: 2026, month: 1, day: 1))!
        let frenchieRef = cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!
        let frenchie = DogProfileDTO(name: "法斗", breed: "法国斗牛犬", birthday: frenchieBirth, energyLevel: .low)
        let frenchieGuide = ExerciseGoalEngine.guidance(for: frenchie, referenceDate: frenchieRef)
        #expect(frenchieGuide.isPuppyProtectionMode == true)
        #expect((frenchieGuide.singleWalkCapMinutes ?? 999) <= 20)
        #expect(frenchieGuide.dailyGoalMinutes <= 40)

        // 14 月龄高能量犬（成犬目标 90 分/天）单次上限 <= 45、每日 <= 90
        let bcBirth = cal.date(from: DateComponents(year: 2025, month: 10, day: 1))!
        let bc = DogProfileDTO(name: "边牧", breed: "边境牧羊犬", birthday: bcBirth, energyLevel: .high)
        let bcGuide = ExerciseGoalEngine.guidance(for: bc, referenceDate: frenchieRef)
        #expect(bcGuide.isPuppyProtectionMode == true)
        #expect((bcGuide.singleWalkCapMinutes ?? 999) <= 45)
        #expect(bcGuide.dailyGoalMinutes <= 90)

        #expect(ExerciseGoalEngine.evaluateSessionCap(activeSeconds: 510, singleWalkCapMinutes: 10) == .approaching(remainingSeconds: 90))
        #expect(ExerciseGoalEngine.evaluateSessionCap(activeSeconds: 615, singleWalkCapMinutes: 10) == .exceeded(overSeconds: 15))
    }

    @Test("成年高能量犬默认每日目标 90 分钟")
    func adultHighEnergyGuidance() {
        let cal = ChineseFormat.calendar
        let birthday = cal.date(from: DateComponents(year: 2024, month: 1, day: 1))!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 12))!
        let dog = DogProfileDTO(name: "可乐", breed: "边境牧羊犬", birthday: birthday, energyLevel: .high)
        let guide = ExerciseGoalEngine.guidance(for: dog, referenceDate: ref)

        #expect(guide.isPuppyProtectionMode == false)
        #expect(guide.singleWalkCapMinutes == nil)
        #expect(guide.dailyGoalMinutes == 90)
    }

    @Test("GPX 1.1 往返与边界解析（命名空间、CDATA、extensions 隔离、缺失时间、非法坐标）")
    func gpxRoundTripAndEdgeCases() throws {
        let start = Date(timeIntervalSince1970: 1_765_526_400)
        let walkID = UUID()
        let walk = WalkRecordDTO(
            id: walkID,
            startDate: start,
            endDate: start.addingTimeInterval(600),
            activeSeconds: 600,
            distanceMeters: 620,
            source: .watch,
            placeName: "深圳湾公园",
            events: [
                WalkEventDTO(
                    walkID: walkID,
                    type: .poop,
                    timestamp: start.addingTimeInterval(180),
                    latitude: 22.5210,
                    longitude: 113.9410,
                    stoolScore: 2,
                    note: "成型不错"
                ),
                WalkEventDTO(
                    walkID: walkID,
                    type: .pee,
                    timestamp: start.addingTimeInterval(240),
                    latitude: 22.5215,
                    longitude: 113.9415,
                    note: nil
                )
            ],
            points: [
                RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5200, longitude: 113.9400, altitude: 5),
                RoutePoint(timestampOffsetSeconds: 300, latitude: 22.5220, longitude: 113.9420, altitude: 6),
                RoutePoint(timestampOffsetSeconds: 600, latitude: 22.5240, longitude: 113.9440, altitude: 5.5)
            ]
        )

        let gpxString = GPXCodec.exportGPX(for: walk)
        #expect(gpxString.contains("<gpx"))
        #expect(gpxString.contains("深圳湾公园"))

        let parsed = try GPXCodec.parseGPX(data: Data(gpxString.utf8), defaultWalkerName: "朋友代遛")
        #expect(parsed.points.count == 3)
        #expect(parsed.events.count == 2)
        #expect(parsed.events[0].type == .poop)
        #expect(parsed.events[0].note == "成型不错")
        #expect(parsed.events[1].note == nil) // 无备注事件不应被 displayName 污染
        #expect(parsed.distanceMeters > 500)

        // 命名空间前缀 + CDATA + extensions 内同名标签 + 混合缺失时间戳 + 非法坐标过滤
        let trickyGPX = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx:gpx version="1.1" xmlns:gpx="http://www.topografix.com/GPX/1/1" xmlns:ext="http://example.com/ext">
          <gpx:trk>
            <gpx:name><![CDATA[莲花山 & 草坪]]></gpx:name>
            <gpx:trkseg>
              <gpx:trkpt lat="22.5500" lon="114.0500">
                <gpx:ele>15.0</gpx:ele>
                <gpx:time>2026-12-10T08:00:00Z</gpx:time>
                <gpx:extensions><ext:ele>9999.0</ext:ele><ext:time>2099-01-01T00:00:00Z</ext:time></gpx:extensions>
              </gpx:trkpt>
              <gpx:trkpt lat="22.5505" lon="114.0505"></gpx:trkpt>
              <gpx:trkpt lat="999.0" lon="NaN"></gpx:trkpt>
              <gpx:trkpt lat="22.5510" lon="114.0510">
                <gpx:time>2026-12-10T08:05:00Z</gpx:time>
              </gpx:trkpt>
            </gpx:trkseg>
          </gpx:trk>
        </gpx:gpx>
        """
        let tricky = try GPXCodec.parseGPX(data: Data(trickyGPX.utf8))
        #expect(tricky.placeName == "莲花山 & 草坪")
        #expect(tricky.points.count == 3) // 非法坐标已过滤
        #expect(tricky.points[0].altitude == 15.0) // 未被 extensions 内 <ele> 污染
        #expect(tricky.activeSeconds == 300) // 未被缺失时间点破坏时间轴
    }

    @Test("隐私脱敏：未设家坐标 Fail-Closed + 家半径脱敏 placeName 与环形质心")
    func privacyRedactionFailClosedAndPlaceGuard() {
        let home = GeoCoordinate(latitude: 22.5400, longitude: 113.9500)
        let start = Date()
        let walkID = UUID()
        let walk = WalkRecordDTO(
            id: walkID,
            startDate: start,
            endDate: start.addingTimeInterval(900),
            activeSeconds: 900,
            distanceMeters: 1200,
            source: .watch,
            placeName: "阳光花园3栋",
            cityName: "深圳市",
            events: [
                WalkEventDTO(walkID: walkID, type: .pee, timestamp: start.addingTimeInterval(60), latitude: 22.5402, longitude: 113.9501),
                WalkEventDTO(walkID: walkID, type: .poop, timestamp: start.addingTimeInterval(300), latitude: 22.5465, longitude: 113.9500, stoolScore: 2)
            ],
            points: [
                RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500),
                RoutePoint(timestampOffsetSeconds: 120, latitude: 22.5405, longitude: 113.9502),
                RoutePoint(timestampOffsetSeconds: 300, latitude: 22.5465, longitude: 113.9500)
            ]
        )

        // 1. Fail-Closed：homeRadius 但未设置家坐标 -> 降级 placeNameOnly，绝不泄露坐标与门牌
        let noHomeSettings = AgentPrivacySettings(mode: .homeRadius, homeCenter: nil, homeRadiusMeters: 200)
        #expect(PrivacyRedactor.effectiveMode(for: noHomeSettings) == .placeNameOnly)
        let failClosed = PrivacyRedactor.redact(walk: walk, settings: noHomeSettings)
        #expect(failClosed.points.isEmpty)
        #expect(failClosed.placeName == nil)
        #expect(failClosed.events.allSatisfy { $0.latitude == nil && $0.longitude == nil })
        #expect(failClosed.cityName == "深圳市")

        // 2. 已设置家坐标：裁除家半径（含确定性抖动）并脱敏 placeName
        let settings = AgentPrivacySettings(mode: .homeRadius, homeCenter: home, homeRadiusMeters: 200)
        let redacted = PrivacyRedactor.redact(walk: walk, settings: settings)
        #expect(redacted.points.count == 1)
        #expect(redacted.placeName == "家附近")
        #expect(redacted.events[0].latitude == nil)
        #expect(redacted.events[1].latitude != nil)

        // 3. 环形轨迹质心落回家中心时，places 脱敏剥离质心坐标
        let ringCluster = PlaceCluster(
            id: "ring",
            title: "阳光花园",
            city: "深圳市",
            centroid: GeoCoordinate(latitude: 22.5401, longitude: 113.9501),
            walkIDs: [walkID],
            lastVisited: start,
            totalActiveSeconds: 900,
            totalDistanceMeters: 1200
        )
        let safePlaces = PrivacyRedactor.redact(places: [ringCluster], settings: settings)
        #expect(safePlaces.first?.centroid == nil)
        #expect(safePlaces.first?.title == "家附近")
    }

    @Test("地点聚类（含无坐标模式与 bounds 摘要模式）与 30 km 远途旅行建议准确")
    func placeClusteringAndTripDetection() {
        let shenzhenHome = GeoCoordinate(latitude: 22.5431, longitude: 114.0579)
        let t0 = Date(timeIntervalSince1970: 1_765_500_000)

        let local1 = WalkRecordDTO(
            startDate: t0,
            endDate: t0.addingTimeInterval(900),
            activeSeconds: 900,
            distanceMeters: 800,
            source: .watch,
            placeName: "莲花山公园",
            cityName: "深圳市",
            bounds: GeoBounds(minLat: 22.552, maxLat: 22.554, minLon: 114.058, maxLon: 114.060)
        )
        let local2 = WalkRecordDTO(
            startDate: t0.addingTimeInterval(86400),
            endDate: t0.addingTimeInterval(87300),
            activeSeconds: 900,
            distanceMeters: 850,
            source: .watch,
            placeName: "莲花山公园",
            cityName: "深圳市",
            points: [RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5535, longitude: 114.0592)]
        )
        let gzTripWalk = WalkRecordDTO(
            startDate: t0.addingTimeInterval(172800),
            endDate: t0.addingTimeInterval(174600),
            activeSeconds: 1800,
            distanceMeters: 1600,
            source: .watch,
            placeName: "大学城中心湖",
            cityName: "广州市",
            points: [RoutePoint(timestampOffsetSeconds: 0, latitude: 23.052, longitude: 113.392)]
        )

        let clusters = PlaceClusterEngine.cluster(walks: [local1, local2, gzTripWalk])
        #expect(clusters.count == 2)
        #expect(clusters.first?.visitCount == 2)

        let nameClusters = PlaceClusterEngine.clusterByNameOnly(walks: [local1, local2, gzTripWalk])
        #expect(nameClusters.count == 2)
        #expect(nameClusters.allSatisfy { $0.centroid == nil })

        let suggestions = PlaceClusterEngine.detectTripSuggestions(
            walks: [local1, local2, gzTripWalk],
            existingTrips: [],
            homeCenter: shenzhenHome,
            thresholdKm: 30
        )
        #expect(suggestions.count == 1)
        #expect(suggestions.first?.city == "广州市")
        #expect((suggestions.first?.distanceFromHomeKm ?? 0) > 70)
    }

    @Test("导入去重引擎：IoU 防短散步误判 & 多狗并发不误判")
    func deduplicationIoUAndMultiDog() {
        let dogA = UUID()
        let dogB = UUID()
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_765_600_000)
        let end = start.addingTimeInterval(3600) // 60 分钟
        let existing = [ExistingWalkFingerprint(id: id, startDate: start, endDate: end, dogIDs: [dogA])]

        // 1. 同一 UUID 必判重
        let sameID = WalkRecordDTO(id: id, startDate: start, endDate: end, activeSeconds: 3600, distanceMeters: 2500, source: .importFile)
        #expect(DeduplicationEngine.findDuplicate(for: sameID, against: existing) == .exactID(id))

        // 2. 高度重叠同狗（IoU > 0.9）判重
        let overlapped = WalkRecordDTO(
            startDate: start.addingTimeInterval(60),
            endDate: end.addingTimeInterval(60),
            activeSeconds: 3600,
            distanceMeters: 2500,
            source: .importFile,
            dogIDs: [dogA]
        )
        if case .timeOverlap(let matchedID, let ratio) = DeduplicationEngine.findDuplicate(for: overlapped, against: existing) {
            #expect(matchedID == id)
            #expect(ratio > 0.9)
        } else {
            Issue.record("预期检测到高度重叠重复记录")
        }

        // 3. 5 分钟短散步嵌套在 60 分钟窗口内（IoU = 5/60 < 0.7），不应误判
        let shortNested = WalkRecordDTO(
            startDate: start.addingTimeInterval(600),
            endDate: start.addingTimeInterval(900),
            activeSeconds: 300,
            distanceMeters: 250,
            source: .importFile,
            dogIDs: [dogA]
        )
        #expect(DeduplicationEngine.findDuplicate(for: shortNested, against: existing) == nil)

        // 4. 同时段遛另一只狗（dogIDs 无交集），不应误判
        let otherDogConcurrent = WalkRecordDTO(
            startDate: start,
            endDate: end,
            activeSeconds: 3600,
            distanceMeters: 2400,
            source: .importFile,
            dogIDs: [dogB]
        )
        #expect(DeduplicationEngine.findDuplicate(for: otherDogConcurrent, against: existing) == nil)
    }

    @Test("内置社会化清单包含 40 项且 UUID 唯一")
    func socializationCatalogIntegrity() {
        let items = SocializationCatalog.builtinItems
        #expect(items.count == 40)
        #expect(Set(items.map(\.id)).count == 40)
        #expect(Set(items.map(\.category)).count == SocializationCatalog.categories.count)
    }

    @Test("GeoMath 漂移过滤、重锚防死锁、抽稀与 RouteCodec 防 NaN 编码")
    func geoMathAndRouteCodecSafety() {
        // 1 秒跳变 115m（414 km/h）必须被过滤
        let spikePts = [
            RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500),
            RoutePoint(timestampOffsetSeconds: 1, latitude: 22.54104, longitude: 113.9500), // ~115m in 1s -> spike!
            RoutePoint(timestampOffsetSeconds: 10, latitude: 22.5401, longitude: 113.9500)  // ~11m in 10s -> valid
        ]
        let dist = GeoMath.totalDistanceMeters(points: spikePts)
        #expect(dist > 5 && dist < 30)

        // 隧道/暂停断连 60 秒移动 300m 应触发重锚而不是永久死锁
        let prev = RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500)
        let afterTunnel = RoutePoint(timestampOffsetSeconds: 60, latitude: 22.5430, longitude: 113.9500, horizontalAccuracy: 12)
        // 333m / 60s = 5.55 m/s <= 12 m/s -> 直接接受；若是 1000m / 60s = 16.7 m/s -> 触发重锚
        let farAfterPause = RoutePoint(timestampOffsetSeconds: 60, latitude: 22.5500, longitude: 113.9500, horizontalAccuracy: 12)
        #expect(GeoMath.evaluateLiveStep(from: prev, to: afterTunnel) != .reject)
        #expect(GeoMath.evaluateLiveStep(from: prev, to: farAfterPause) == .acceptAsReanchor)

        // 抽稀测试：真正调用 GeoMath.thin
        let dense = (0..<20).map { i in
            RoutePoint(timestampOffsetSeconds: Double(i), latitude: 22.540 + Double(i) * 0.00001, longitude: 113.950)
        }
        let thinned = GeoMath.thin(points: dense, minDistanceMeters: 5, minIntervalSeconds: 2)
        #expect(thinned.count < dense.count)
        #expect(thinned.first == dense.first)
        #expect(thinned.last == dense.last)

        // RouteCodec 遇 NaN 不得清空整条轨迹
        let mixed = [
            RoutePoint(timestampOffsetSeconds: 0, latitude: 22.540, longitude: 113.950, altitude: 10),
            RoutePoint(timestampOffsetSeconds: 5, latitude: .nan, longitude: 113.951, altitude: 10),
            RoutePoint(timestampOffsetSeconds: 10, latitude: 22.541, longitude: 113.951, altitude: .infinity)
        ]
        let decoded = RouteCodec.decode(RouteCodec.encode(mixed))
        #expect(decoded.count == 2)
        #expect(decoded[1].altitude == nil)
    }

    @Test("气象建议引擎：区分日间烫爪、夜间闷热防中暑、雷雨与低温降雪")
    func pawHeatAdvisorScenarios() {
        // 深圳夏日晴天 27°C（估算柏油 ~52°C）-> 高温防烫爪
        let hotDay = WalkWeatherSnapshot(temperatureC: 27, apparentTemperatureC: 30, relativeHumidity: 70, condition: .clear, isDaylight: true, uvIndex: 8)
        let hotAdvice = PawHeatAdvisor.evaluate(hotDay)
        #expect(hotAdvice.level == .hotDanger)
        #expect((hotAdvice.estimatedAsphaltC ?? 0) >= 52)

        // 夏夜 30°C -> 不应报“32°C 柏油路防烫爪”，应报夜间闷热防中暑
        let hotNight = WalkWeatherSnapshot(temperatureC: 30, apparentTemperatureC: 35, relativeHumidity: 80, condition: .clear, isDaylight: false)
        let nightAdvice = PawHeatAdvisor.evaluate(hotNight)
        #expect(nightAdvice.level == .warmCaution)
        #expect(nightAdvice.estimatedAsphaltC == nil)
        #expect(!nightAdvice.headline.contains("烫爪"))

        // 暴雪 -3°C -> 低温防冻爪
        let snowy = WalkWeatherSnapshot(temperatureC: -3, apparentTemperatureC: -8, relativeHumidity: 85, condition: .snow, isDaylight: true)
        #expect(PawHeatAdvisor.evaluate(snowy).level == .freezingSnow)

        // 雨天
        let rainy = WalkWeatherSnapshot(temperatureC: 24, apparentTemperatureC: 25, relativeHumidity: 90, condition: .rain, isDaylight: true)
        #expect(PawHeatAdvisor.evaluate(rainy).level == .rainy)

        // 舒适
        let nice = WalkWeatherSnapshot(temperatureC: 21, apparentTemperatureC: 21, relativeHumidity: 55, condition: .partlyCloudy, isDaylight: true)
        #expect(PawHeatAdvisor.evaluate(nice).level == .comfortable)
    }

    @Test("忘关遛狗检测：挂钟时间基抗暂停、重返首点计时与室内 GPS 漂移窗口")
    func autoEndDetectorPauseAndJitter() {
        let home = GeoCoordinate(latitude: 22.5400, longitude: 113.9500)
        // 0s 出门 -> 180s 在外 440m -> 420s 回到家门口
        let pts = [
            RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500),
            RoutePoint(timestampOffsetSeconds: 180, latitude: 22.5440, longitude: 113.9500),
            RoutePoint(timestampOffsetSeconds: 420, latitude: 22.5401, longitude: 113.9500)
        ]
        // 刚回到家 3 分钟（600 - 420 = 180s < 480s）：不应因 600 - 180 = 420 或更长步行而过早误报
        let tooEarly = AutoEndDetector.evaluate(points: pts, wallClockElapsedSeconds: 700, activeElapsedSeconds: 500, homeCenter: home)
        #expect(tooEarly == nil)

        // 回到家停留 9 分钟（960 - 420 = 540s >= 480s），即使中途暂停过 200s（active = 760s）仍准确触发
        let homeResult = AutoEndDetector.evaluate(points: pts, wallClockElapsedSeconds: 960, activeElapsedSeconds: 760, homeCenter: home)
        if case .returnedHome(let mins) = homeResult {
            #expect(mins == 9)
        } else {
            Issue.record("预期检测到已回到家停留 9 分钟")
        }

        // 室内静止 11 分钟且每分钟有 4m 小漂移，仍应触发 stationaryTooLong
        var jitterPts: [RoutePoint] = [
            RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500)
        ]
        for min in 1...12 {
            let delta = (min % 2 == 0) ? 0.00003 : 0.0 // ~3.3m 抖动
            jitterPts.append(RoutePoint(timestampOffsetSeconds: Double(min * 60), latitude: 22.5440 + delta, longitude: 113.9500))
        }
        let jitterResult = AutoEndDetector.evaluate(points: jitterPts, wallClockElapsedSeconds: 720, activeElapsedSeconds: 720, homeCenter: nil)
        if case .stationaryTooLong = jitterResult {
            // ok
        } else {
            Issue.record("预期室内小幅 GPS 漂移也能触发长时间静止提醒")
        }
    }

    @Test("周/月统计多狗严格隔离、小组件跨午夜归零与布局规范清洗")
    func analyticsWidgetRolloverAndLayoutSanitize() {
        let dogA = UUID()
        let dogB = UUID()
        let now = Date()
        let walkA = WalkRecordDTO(startDate: now.addingTimeInterval(-1800), endDate: now, activeSeconds: 1200, distanceMeters: 1100, source: .watch, dogIDs: [dogA])
        let walkB = WalkRecordDTO(startDate: now.addingTimeInterval(-900), endDate: now, activeSeconds: 600, distanceMeters: 500, source: .phone, dogIDs: [dogB])
        let evA = WalkEventDTO(walkID: walkA.id, type: .poop, timestamp: now, stoolScore: 2, dogID: dogA)
        let evB = WalkEventDTO(walkID: nil, type: .pee, timestamp: now, dogID: dogB)

        let reportA = WalkAnalyticsEngine.buildReport(walks: [walkA, walkB], events: [evA, evB], dogID: dogA, period: .week, referenceDate: now)
        #expect(reportA.totalWalks == 1)
        #expect(reportA.totalPoops == 1)
        #expect(reportA.totalPees == 0)

        // 小组件跨午夜自动归零
        let yesterday = ChineseFormat.calendar.date(byAdding: .day, value: -1, to: now)!
        let oldSnap = WidgetWalkSnapshot(todayWalkCount: 3, todayActiveSeconds: 2400, updatedAt: yesterday)
        #expect(oldSnap.effectiveTodayWalkCount(at: now) == 0)
        #expect(oldSnap.effectiveTodayActiveSeconds(at: now) == 0)

        // 布局清洗：非法 hex、重复按钮、超长文本与空指标兜底
        let dirty = AgentUILayoutSpec(
            theme: .oatLatte,
            customAccentHex: "not-a-color",
            customGreeting: String(repeating: "好", count: 100),
            phoneHomeModules: [.init(kind: .agentBriefing, enabled: true), .init(kind: .agentBriefing, enabled: false)],
            watchLayout: WatchLayoutSpec(defaultActivePage: 9, quickButtons: [.pee, .pee], quickSocialTitles: [], primaryMetrics: [])
        ).sanitized()
        #expect(dirty.customAccentHex == nil)
        #expect((dirty.customGreeting?.count ?? 0) == 60)
        #expect(dirty.phoneHomeModules.count == PhoneHomeModuleKind.builtinCases.count)
        #expect(dirty.watchLayout.defaultActivePage == 2)
        #expect(dirty.watchLayout.quickButtons == [.pee])
        #expect(!dirty.watchLayout.primaryMetrics.isEmpty)
        #expect(!dirty.watchLayout.quickSocialTitles.isEmpty)
    }

    @Test("Agent inbox 布局提案 JSON 兼容带小数秒时间戳与未知枚举容错")
    func agentInboxLayoutProposalDecoding() throws {
        let json = """
        {
          "id": "a05cd341-cb46-4f00-b47f-ebf2fb5b6469",
          "createdAt": "2026-12-12T10:14:29.499798Z",
          "proposedBy": "OpenClaw",
          "kind": "uiLayout",
          "text": "按幼犬社会化计划调整布局",
          "uiLayout": {
            "schemaVersion": "1.0",
            "theme": "oatLatte",
            "cornerStyle": "unknownStyle",
            "customGreeting": "周末带狗狗去海边草坪吹吹风",
            "agentBriefing": {
              "title": "今日散步小贴士",
              "message": "先在安静草坪练 15 分钟随行和召回。",
              "badge": "Agent 晨报",
              "updatedBy": "OpenClaw",
              "updatedAt": "2026-12-12T10:14:29.499798Z"
            },
            "phoneHomeModules": [
              { "kind": "greetingHeader", "enabled": true },
              { "kind": "futureUnknownModule", "enabled": true },
              { "kind": "agentBriefing", "enabled": true }
            ],
            "watchLayout": {
              "defaultActivePage": 1,
              "quickButtons": ["pee", "poop", "social", "water"],
              "quickSocialTitles": ["自行车经过", "电梯开门"],
              "idleTipText": "微风 22°C · 地面舒适"
            },
            "updatedAt": "2026-12-12T10:14:29Z"
          },
          "timestamp": "2026-12-12T10:14:29.499798Z"
        }
        """
        let proposal = try DogWalkJSON.makeDecoder().decode(AgentInboxProposal.self, from: Data(json.utf8))
        #expect(proposal.kind == .uiLayout)
        #expect(proposal.uiLayout?.theme == .oatLatte)
        #expect(proposal.uiLayout?.cornerStyle == .cozy)
        let clean = proposal.uiLayout?.sanitized()
        #expect(clean?.phoneHomeModules.count == PhoneHomeModuleKind.builtinCases.count)
        #expect(!(clean?.watchLayout.primaryMetrics.isEmpty ?? true))
    }

    @Test("Agent UI DSL v2 全权限设计 Token、Tab 防锁死、双列自定义卡片与手表页面编排")
    func agentFullAuthorityUIDSLv2() throws {
        let spec = AgentUILayoutSpec(
            theme: .sunlitMeadow,
            phoneHomeModules: [
                .init(kind: .todayProgressHero, enabled: true, customTitle: "Zero 今日能量", hiddenElements: ["watchBadge"]),
                .init(kind: .customCard, enabled: true, columnSpan: 1, customCardID: "card-kpi"),
                .init(kind: .customCard, enabled: true, columnSpan: 1, customCardID: "card-todo"),
                .init(kind: .recentWalks, enabled: true, maxItems: 5)
            ],
            watchLayout: WatchLayoutSpec(
                defaultActivePage: 0,
                quickButtons: [.poop, .pee],
                accentHex: "00c896",
                pageOrder: [.quickLog, .status],
                buttonLabels: ["pee": "尿", "poop": "便"],
                idleHeadline: "Zero 出发"
            ),
            designedBy: "Claude Code",
            themeTokens: AgentThemeTokens(
                customThemeName: "京都抹茶手账",
                appearance: .light,
                surfaceStyle: .liquidGlass,
                typography: .editorialSerif,
                density: .compact,
                cardCornerRadius: 24,
                shadowIntensity: 0.4,
                lightPalette: AgentColorPaletteOverride(
                    canvasHex: "f4f7f2",
                    cardHex: "ffffff",
                    accentHex: "2f7d57"
                )
            ),
            navigationTabs: [
                .init(kind: .walks, enabled: true, customTitle: "出门"),
                .init(kind: .dogs, enabled: true, customTitle: "Zero"),
                .init(kind: .footprints, enabled: false),
                .init(kind: .settings, enabled: false) // 即使尝试关闭设置 Tab，sanitized 必须强保防止锁死
            ],
            defaultTab: .footprints, // 指向被隐藏 Tab 时自动回退到首个启用 Tab
            phoneChrome: AgentPhoneChromeSpec(
                homeTitle: "带 Zero 去",
                toolbarActions: [.openStats, .openManualWalk]
            ),
            customCards: [
                AgentCustomCardSpec(
                    id: "card-kpi",
                    template: .metrics,
                    title: "本周节奏",
                    items: [.init(label: "均值", value: "28 分")]
                ),
                AgentCustomCardSpec(
                    id: "card-todo",
                    template: .checklist,
                    title: "出门清单",
                    items: [.init(label: "拾便袋", done: true), .init(label: "便携水杯", done: false)]
                )
            ]
        ).sanitized()

        #expect(spec.themeTokens?.customThemeName == "京都抹茶手账")
        #expect(spec.themeTokens?.lightPalette?.accentHex == "#2F7D57")
        #expect(spec.effectiveNavigationTabs.first(where: { $0.kind == .settings })?.enabled == true)
        #expect(spec.defaultTab == .walks)
        #expect(spec.phoneHomeModules.filter { $0.kind == .customCard }.count == 2)
        #expect(spec.watchLayout.accentHex == "#00C896")
        // 手表 pageOrder 必须自动保留 controls 页作为暂停/结束保险丝
        #expect(spec.watchLayout.effectivePageOrder.contains(.controls))
        #expect(spec.watchLayout.label(for: .pee) == "尿")
    }

    @Test("中国大陆 WGS-84 ↔ GCJ-02 坐标纠偏精度与港澳台/海外直通")
    func chinaCoordinateTransformPrecision() {
        // 深圳国际会展中心/国展南附近（中国大陆，必须做 GCJ-02 纠偏，偏移约 400–650m）
        let shenzhen = GeoCoordinate(latitude: 22.705, longitude: 113.780)
        #expect(ChinaCoordinateTransform.isInMainlandChina(shenzhen))
        let display = ChinaCoordinateTransform.wgs84ToMapDisplay(shenzhen)
        let shiftMeters = GeoMath.distanceMeters(from: shenzhen, to: display)
        #expect(shiftMeters > 300 && shiftMeters < 800)

        // 高精度逆解回 WGS-84 误差必须小于 0.5 米
        let roundTrip = ChinaCoordinateTransform.mapDisplayToWGS84(display)
        let roundTripError = GeoMath.distanceMeters(from: shenzhen, to: roundTrip)
        #expect(roundTripError < 0.5)

        // 香港中环、台北 101、旧金山均不得被误纠偏
        let hongKong = GeoCoordinate(latitude: 22.2819, longitude: 114.1588)
        let taipei = GeoCoordinate(latitude: 25.0339, longitude: 121.5645)
        let sf = GeoCoordinate(latitude: 37.7749, longitude: -122.4194)
        #expect(!ChinaCoordinateTransform.isInMainlandChina(hongKong))
        #expect(!ChinaCoordinateTransform.isInMainlandChina(taipei))
        #expect(!ChinaCoordinateTransform.isInMainlandChina(sf))
        #expect(ChinaCoordinateTransform.wgs84ToMapDisplay(hongKong) == hongKong)
        #expect(ChinaCoordinateTransform.wgs84ToMapDisplay(sf) == sf)
    }

    @Test("粘贴解析任意 AI 聊天回复中的 Markdown JSON 块与 snake_case 兼容")
    func agentLayoutJSONExtractorHandlesChatReplies() throws {
        let chatReply = """
        好的！我为 Zero 设计了一套清新海盐薄荷主题，并把出门清单放到了首页：

        ```json
        {
          "designed_by": "ChatGPT",
          "reason": "清爽双列仪表盘",
          "theme_tokens": {
            "customThemeName": "海盐薄荷",
            "surfaceStyle": "liquidGlass",
            "typography": "rounded",
            "lightPalette": { "canvasHex": "#eef7f5", "accentHex": "#1c8a72" }
          },
          "custom_cards": [
            { "id": "pack", "template": "checklist", "title": "出门清单", "items": [{"label": "拾便袋", "done": true}] }
          ],
          "watch_accent_hex": "#1c8a72"
        }
        ```

        复制整段回到「带狗去」粘贴即可应用～
        """

        let parsed = try AgentLayoutJSONExtractor.parse(rawText: chatReply, mergingOnto: .default)
        #expect(parsed.designerName == "ChatGPT")
        #expect(parsed.layout.themeTokens?.customThemeName == "海盐薄荷")
        #expect(parsed.layout.themeTokens?.surfaceStyle == .liquidGlass)
        #expect(parsed.layout.themeTokens?.lightPalette?.accentHex == "#1C8A72")
        #expect(parsed.layout.customCards?.first?.title == "出门清单")
        #expect(parsed.layout.watchLayout.accentHex == "#1C8A72")
        // 增量合并保留了原有的内置模块
        #expect(parsed.layout.phoneHomeModules.contains(where: { $0.kind == .todayProgressHero }))
    }
}
