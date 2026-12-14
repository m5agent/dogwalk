import Foundation
import Testing
@testable import DogWalkCore

@Suite("DogWalkCore 领域引擎与编解码测试")
struct DogWalkCoreTests {

    @Test("幼犬保护模式与社会化窗口期计算准确")
    func puppyGuidanceForNineWeekPuppy() {
        var comps = DateComponents(year: 2026, month: 6, day: 1)
        let cal = ChineseFormat.calendar
        let birthday = cal.date(from: comps)!
        comps = DateComponents(year: 2026, month: 8, day: 9)
        let ref = cal.date(from: comps)!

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

    @Test("GPX 1.1 导出与回解析保留轨迹、里程与事件")
    func gpxRoundTrip() throws {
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
        #expect(parsed.events.count == 1)
        #expect(parsed.events.first?.type == .poop)
        #expect(parsed.distanceMeters > 500)
        #expect(parsed.walkerName == "朋友代遛")
    }

    @Test("家附近隐私区脱敏能可靠裁除家半径内轨迹与事件坐标")
    func privacyRedactionHomeRadius() {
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
            placeName: "小区附近",
            cityName: "深圳市",
            events: [
                // 家门口 50m 内
                WalkEventDTO(walkID: walkID, type: .pee, timestamp: start.addingTimeInterval(60), latitude: 22.5402, longitude: 113.9501),
                // 离家 ~600m
                WalkEventDTO(walkID: walkID, type: .poop, timestamp: start.addingTimeInterval(300), latitude: 22.5455, longitude: 113.9500, stoolScore: 2)
            ],
            points: [
                RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500),
                RoutePoint(timestampOffsetSeconds: 120, latitude: 22.5405, longitude: 113.9502),
                RoutePoint(timestampOffsetSeconds: 300, latitude: 22.5455, longitude: 113.9500)
            ]
        )

        let settings = AgentPrivacySettings(mode: .homeRadius, homeCenter: home, homeRadiusMeters: 200)
        let redacted = PrivacyRedactor.redact(walk: walk, settings: settings)

        #expect(redacted.points.count == 1)
        #expect(redacted.events[0].latitude == nil)
        #expect(redacted.events[1].latitude != nil)

        let placeOnly = PrivacyRedactor.redact(walk: walk, settings: AgentPrivacySettings(mode: .placeNameOnly))
        #expect(placeOnly.points.isEmpty)
        #expect(placeOnly.events.allSatisfy { $0.latitude == nil && $0.longitude == nil })
        #expect(placeOnly.cityName == "深圳市")
    }

    @Test("地点聚类与 30 km 远途旅行自动建议准确")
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
            points: [RoutePoint(timestampOffsetSeconds: 0, latitude: 22.553, longitude: 114.059)]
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
        // 广州大学城，离深圳 > 80 km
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

    @Test("导入去重引擎按 UUID 与时间重叠准确识别重复记录")
    func deduplicationWorks() {
        let id = UUID()
        let start = Date(timeIntervalSince1970: 1_765_600_000)
        let end = start.addingTimeInterval(1200)
        let existing = [ExistingWalkFingerprint(id: id, startDate: start, endDate: end)]

        let sameID = WalkRecordDTO(id: id, startDate: start, endDate: end, activeSeconds: 1200, distanceMeters: 900, source: .importFile)
        #expect(DeduplicationEngine.findDuplicate(for: sameID, against: existing) == .exactID(id))

        let overlapped = WalkRecordDTO(
            startDate: start.addingTimeInterval(60),
            endDate: end.addingTimeInterval(60),
            activeSeconds: 1200,
            distanceMeters: 900,
            source: .importFile
        )
        if case .timeOverlap(let matchedID, let ratio) = DeduplicationEngine.findDuplicate(for: overlapped, against: existing) {
            #expect(matchedID == id)
            #expect(ratio > 0.9)
        } else {
            Issue.record("预期检测到时间重叠重复记录")
        }
    }

    @Test("内置社会化清单包含 40 项且 UUID 唯一")
    func socializationCatalogIntegrity() {
        let items = SocializationCatalog.builtinItems
        #expect(items.count == 40)
        #expect(Set(items.map(\.id)).count == 40)
        #expect(Set(items.map(\.category)).count == SocializationCatalog.categories.count)
    }

    @Test("RouteCodec 压缩往返与抽稀稳定")
    func routeCodecRoundTrip() {
        let pts = (0..<10).map { i in
            RoutePoint(
                timestampOffsetSeconds: Double(i * 5),
                latitude: 22.540 + Double(i) * 0.0002,
                longitude: 113.950 + Double(i) * 0.0002,
                horizontalAccuracy: 6,
                altitude: 12.3
            )
        }
        let encoded = RouteCodec.encode(pts)
        let decoded = RouteCodec.decode(encoded)
        #expect(decoded.count == pts.count)
        #expect(abs(decoded[5].latitude - pts[5].latitude) < 0.00001)
    }

    @Test("高温烫爪气象引擎能区分深圳夏日烫爪风险、雨天与舒适气温")
    func pawHeatAdvisorAccuracy() {
        let hotShenzhen = WalkWeatherSnapshot(temperatureC: 32, apparentTemperatureC: 36, relativeHumidity: 72, weatherCode: 0, isDaylight: true)
        let hotAdvice = PawHeatAdvisor.evaluate(hotShenzhen)
        #expect(hotAdvice.level == .hotDanger)
        #expect((hotAdvice.estimatedAsphaltC ?? 0) >= 54)

        let rainy = WalkWeatherSnapshot(temperatureC: 24, apparentTemperatureC: 25, relativeHumidity: 90, weatherCode: 63, isDaylight: true)
        #expect(PawHeatAdvisor.evaluate(rainy).level == .rainy)

        let nice = WalkWeatherSnapshot(temperatureC: 21, apparentTemperatureC: 21, relativeHumidity: 55, weatherCode: 2, isDaylight: true)
        #expect(PawHeatAdvisor.evaluate(nice).level == .comfortable)
    }

    @Test("忘关遛狗检测能识别到家停留与长时间静止")
    func autoEndDetectorWorks() {
        let home = GeoCoordinate(latitude: 22.5400, longitude: 113.9500)
        let pts = [
            RoutePoint(timestampOffsetSeconds: 0, latitude: 22.5400, longitude: 113.9500),
            RoutePoint(timestampOffsetSeconds: 180, latitude: 22.5440, longitude: 113.9500), // 走出 440m
            RoutePoint(timestampOffsetSeconds: 420, latitude: 22.5401, longitude: 113.9500)  // 回到家门口
        ]
        // 回到家停留 9 分钟（960 - 180 >= 480）
        let homeResult = AutoEndDetector.evaluate(points: pts, currentElapsedSeconds: 960, homeCenter: home)
        if case .returnedHome = homeResult {
            // ok
        } else {
            Issue.record("预期检测到已回到家停留")
        }

        // 未设置家，但 11 分钟无新点位
        let idleResult = AutoEndDetector.evaluate(points: [pts[1]], currentElapsedSeconds: 860, homeCenter: nil)
        if case .stationaryTooLong = idleResult {
            // ok
        } else {
            Issue.record("预期检测到长时间静止")
        }
    }

    @Test("周/月统计引擎与 Agent 声明式界面布局规范清洗")
    func analyticsAndLayoutSpecSanitize() {
        let dogID = UUID()
        let now = Date()
        let walk = WalkRecordDTO(startDate: now.addingTimeInterval(-1800), endDate: now, activeSeconds: 1200, distanceMeters: 1100, source: .watch, dogIDs: [dogID])
        let ev1 = WalkEventDTO(walkID: walk.id, type: .poop, timestamp: now, stoolScore: 2, dogID: dogID)
        let ev2 = WalkEventDTO(walkID: nil, type: .pee, timestamp: now, dogID: dogID)

        let report = WalkAnalyticsEngine.buildReport(walks: [walk], events: [ev1, ev2], dogID: dogID, period: .week, referenceDate: now)
        #expect(report.totalWalks == 1)
        #expect(report.totalPoops == 1)
        #expect(report.totalPees == 1)
        #expect(report.dailyBuckets.count == 7)
        #expect(report.stoolDistribution.first?.score == 2)

        // Agent 仅传入部分模块时，sanitized 自动补齐其余模块且不重复
        let partial = AgentUILayoutSpec(
            theme: .oatLatte,
            phoneHomeModules: [.init(kind: .agentBriefing, enabled: true), .init(kind: .agentBriefing, enabled: false)],
            watchLayout: WatchLayoutSpec(defaultActivePage: 9, quickButtons: [], quickSocialTitles: [])
        ).sanitized()
        #expect(partial.phoneHomeModules.count == PhoneHomeModuleKind.allCases.count)
        #expect(partial.watchLayout.defaultActivePage == 2)
        #expect(!partial.watchLayout.quickButtons.isEmpty)
        #expect(!partial.watchLayout.quickSocialTitles.isEmpty)
    }

    @Test("Agent inbox 布局提案 JSON 兼容带小数秒的 ISO-8601 时间戳")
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
            "cornerStyle": "plush",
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
              { "kind": "agentBriefing", "enabled": true }
            ],
            "watchLayout": {
              "defaultActivePage": 1,
              "quickButtons": ["pee", "poop", "social", "water"],
              "quickSocialTitles": ["自行车经过", "电梯开门"],
              "primaryMetrics": ["duration", "distance", "puppyCap"],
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
        #expect(proposal.uiLayout?.agentBriefing?.title == "今日散步小贴士")
        #expect(proposal.uiLayout?.watchLayout.quickSocialTitles == ["自行车经过", "电梯开门"])
        let clean = proposal.uiLayout?.sanitized()
        #expect(clean?.phoneHomeModules.count == PhoneHomeModuleKind.allCases.count)
    }
}
