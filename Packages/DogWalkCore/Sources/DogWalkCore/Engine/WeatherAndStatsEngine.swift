import Foundation

// MARK: - 1. 高温烫爪与气象微提示估算引擎（通用兽医经验参考）

public enum PawHeatRiskLevel: String, Codable, Sendable {
    case cool
    case comfortable
    case warmCaution
    case hotDanger
    case rainy

    public var badgeTitle: String {
        switch self {
        case .cool: "微凉舒适"
        case .comfortable: "适宜出门"
        case .warmCaution: "偏热注意补水"
        case .hotDanger: "高温防烫爪"
        case .rainy: "有雨备毛巾"
        }
    }

    public var systemImage: String {
        switch self {
        case .cool: "wind"
        case .comfortable: "sun.max.fill"
        case .warmCaution: "thermometer.medium"
        case .hotDanger: "flame.fill"
        case .rainy: "cloud.rain.fill"
        }
    }
}

public struct WalkWeatherSnapshot: Codable, Hashable, Sendable {
    public var temperatureC: Double
    public var apparentTemperatureC: Double
    public var relativeHumidity: Int
    public var weatherCode: Int
    public var isDaylight: Bool
    public var fetchedAt: Date
    public var locationLabel: String?

    public init(
        temperatureC: Double,
        apparentTemperatureC: Double,
        relativeHumidity: Int,
        weatherCode: Int,
        isDaylight: Bool,
        fetchedAt: Date = .now,
        locationLabel: String? = nil
    ) {
        self.temperatureC = temperatureC
        self.apparentTemperatureC = apparentTemperatureC
        self.relativeHumidity = relativeHumidity
        self.weatherCode = weatherCode
        self.isDaylight = isDaylight
        self.fetchedAt = fetchedAt
        self.locationLabel = locationLabel
    }
}

public struct PawHeatAdvice: Equatable, Sendable {
    public let level: PawHeatRiskLevel
    /// 基于气温与晴/阴日照的柏油路面经验估算（明确标注为参考值，非实测地温）。
    public let estimatedAsphaltC: Int?
    public let headline: String
    public let detail: String
}

public enum PawHeatAdvisor {
    /// WMO 天气码判定是否降水或雷雨
    public static func isRainy(weatherCode: Int) -> Bool {
        (51...67).contains(weatherCode) || (80...82).contains(weatherCode) || (95...99).contains(weatherCode)
    }

    public static func isSunnyClear(weatherCode: Int) -> Bool {
        weatherCode == 0 || weatherCode == 1 || weatherCode == 2
    }

    public static func evaluate(_ snapshot: WalkWeatherSnapshot) -> PawHeatAdvice {
        let temp = Int(snapshot.temperatureC.rounded())

        if isRainy(weatherCode: snapshot.weatherCode) {
            return PawHeatAdvice(
                level: .rainy,
                estimatedAsphaltC: nil,
                headline: "\(temp)°C · 有雨，出门备好擦脚毛巾",
                detail: "湿滑路面放慢脚步，回家及时吹干脚缝与肚皮，幼犬避免着凉。"
            )
        }

        let asphaltBoost: Double
        if !snapshot.isDaylight {
            asphaltBoost = 2
        } else if snapshot.weatherCode == 0 || snapshot.weatherCode == 1 {
            asphaltBoost = 22
        } else if snapshot.weatherCode == 2 {
            asphaltBoost = 12
        } else {
            asphaltBoost = 6
        }
        let estimatedAsphalt = Int((snapshot.temperatureC + asphaltBoost).rounded())

        if snapshot.temperatureC >= 30 || (snapshot.isDaylight && snapshot.temperatureC >= 25 && estimatedAsphalt >= 51) {
            return PawHeatAdvice(
                level: .hotDanger,
                estimatedAsphaltC: estimatedAsphalt,
                headline: "\(temp)°C · 柏油路估算约 \(estimatedAsphalt)°C，注意防烫爪",
                detail: "建议选树荫或草地、改在早晚凉爽时段出门并随身带水（地温为经验估算，出门前可用手背贴地 5 秒实测）。"
            )
        }

        if snapshot.temperatureC >= 26 || (snapshot.isDaylight && snapshot.temperatureC >= 23 && estimatedAsphalt >= 44) {
            return PawHeatAdvice(
                level: .warmCaution,
                estimatedAsphaltC: estimatedAsphalt,
                headline: "\(temp)°C · 偏暖（估算路面约 \(estimatedAsphalt)°C）",
                detail: "优先走阴凉路与草坪，带好便携饮水，边牧兴奋后注意及时降速散热。"
            )
        }

        if snapshot.temperatureC < 10 {
            return PawHeatAdvice(
                level: .cool,
                estimatedAsphaltC: nil,
                headline: "\(temp)°C · 天气偏凉，适合轻快散步",
                detail: "幼犬毛量尚未完全丰厚，风大时注意控制在外停留时间。"
            )
        }

        return PawHeatAdvice(
            level: .comfortable,
            estimatedAsphaltC: nil,
            headline: "\(temp)°C · 温度舒适，非常适合出门遛弯",
            detail: "体感 \(Int(snapshot.apparentTemperatureC.rounded()))°C，湿度 \(snapshot.relativeHumidity)%，尽情享受散步时光。"
        )
    }
}

// MARK: - 2. 统计分析引擎（周 / 月 / 按狗统计 + 无压力累计里程碑 + 兽医 14 天肠胃摘要）

public enum StatsPeriod: String, CaseIterable, Sendable, Identifiable {
    case week = "近 7 天"
    case month = "近 30 天"
    case all = "全部累计"

    public var id: String { rawValue }
}

public struct DailyWalkBucket: Identifiable, Hashable, Sendable {
    public var id: String { dayKey }
    public let dayKey: String
    public let date: Date
    public let walkCount: Int
    public let activeMinutes: Int
    public let distanceMeters: Double
    public let peeCount: Int
    public let poopCount: Int
}

public struct StoolScoreDistribution: Identifiable, Hashable, Sendable {
    public var id: Int { score }
    public let score: Int
    public let label: String
    public let count: Int
}

public struct WalkAnalyticsReport: Sendable {
    public let period: StatsPeriod
    public let totalWalks: Int
    public let activeDaysCount: Int
    public let totalActiveSeconds: Int
    public let totalDistanceMeters: Double
    public let longestWalkMeters: Double
    public let totalPees: Int
    public let totalPoops: Int
    public let averageWalkMinutes: Int
    public let dailyBuckets: [DailyWalkBucket]
    public let stoolDistribution: [StoolScoreDistribution]
}

public enum WalkAnalyticsEngine {
    public static func buildReport(
        walks: [WalkRecordDTO],
        events: [WalkEventDTO],
        dogID: UUID?,
        period: StatsPeriod,
        referenceDate: Date = .now
    ) -> WalkAnalyticsReport {
        let cal = ChineseFormat.calendar
        let startOfToday = cal.startOfDay(for: referenceDate)

        let cutoff: Date?
        let bucketDays: Int
        switch period {
        case .week:
            cutoff = cal.date(byAdding: .day, value: -6, to: startOfToday)
            bucketDays = 7
        case .month:
            cutoff = cal.date(byAdding: .day, value: -29, to: startOfToday)
            bucketDays = 30
        case .all:
            cutoff = nil
            bucketDays = 14
        }

        let filteredWalks = walks.filter { w in
            let dogOK = dogID == nil || w.dogIDs.contains(dogID!) || w.dogIDs.isEmpty
            let dateOK = cutoff == nil || w.startDate >= cutoff!
            return dogOK && dateOK
        }

        let filteredEvents = events.filter { e in
            let dogOK = dogID == nil || e.dogID == dogID || e.dogID == nil
            let dateOK = cutoff == nil || e.timestamp >= cutoff!
            return dogOK && dateOK
        }

        let totalSec = filteredWalks.reduce(0) { $0 + $1.activeSeconds }
        let totalDist = filteredWalks.reduce(0.0) { $0 + $1.distanceMeters }
        let longest = filteredWalks.map(\.distanceMeters).max() ?? 0
        let activeDays = Set(filteredWalks.map { ChineseFormat.dayKey($0.startDate) }).count
        let totalPees = filteredEvents.filter { $0.type == .pee }.count
        let poops = filteredEvents.filter { $0.type == .poop }

        // 按天生成连续柱状图桶
        var walksByDay: [String: [WalkRecordDTO]] = [:]
        for w in filteredWalks {
            walksByDay[ChineseFormat.dayKey(w.startDate), default: []].append(w)
        }
        var eventsByDay: [String: [WalkEventDTO]] = [:]
        for e in filteredEvents {
            eventsByDay[ChineseFormat.dayKey(e.timestamp), default: []].append(e)
        }

        var buckets: [DailyWalkBucket] = []
        for offset in stride(from: bucketDays - 1, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -offset, to: startOfToday) else { continue }
            let key = ChineseFormat.dayKey(day)
            let dayWalks = walksByDay[key] ?? []
            let dayEvents = eventsByDay[key] ?? []
            buckets.append(DailyWalkBucket(
                dayKey: key,
                date: day,
                walkCount: dayWalks.count,
                activeMinutes: dayWalks.reduce(0) { $0 + $1.activeSeconds } / 60,
                distanceMeters: dayWalks.reduce(0.0) { $0 + $1.distanceMeters },
                peeCount: dayEvents.filter { $0.type == .pee }.count,
                poopCount: dayEvents.filter { $0.type == .poop }.count
            ))
        }

        // 1-7 便便性状统计
        var scoreCounts: [Int: Int] = [:]
        for p in poops {
            if let s = p.stoolScore {
                scoreCounts[s, default: 0] += 1
            }
        }
        let stoolDist = StoolScoreInfo.all.compactMap { info -> StoolScoreDistribution? in
            let c = scoreCounts[info.score] ?? 0
            return c > 0 ? StoolScoreDistribution(score: info.score, label: info.label, count: c) : nil
        }

        let avgMin = filteredWalks.isEmpty ? 0 : (totalSec / filteredWalks.count) / 60

        return WalkAnalyticsReport(
            period: period,
            totalWalks: filteredWalks.count,
            activeDaysCount: activeDays,
            totalActiveSeconds: totalSec,
            totalDistanceMeters: totalDist,
            longestWalkMeters: longest,
            totalPees: totalPees,
            totalPoops: poops.count,
            averageWalkMinutes: avgMin,
            dailyBuckets: buckets,
            stoolDistribution: stoolDist
        )
    }
}

// MARK: - 3. 忘关遛狗检测引擎（到家停留 / 长时间静止兜底）

public enum AutoEndDetectionReason: Equatable, Sendable {
    case returnedHome(stayedMinutes: Int)
    case stationaryTooLong(minutes: Int)

    public var message: String {
        switch self {
        case .returnedHome(let m):
            "检测到你已回到家附近停留约 \(m) 分钟，是否忘记结束本次遛狗？"
        case .stationaryTooLong(let m):
            "已连续约 \(m) 分钟几乎没有移动，要结束并保存本次遛狗吗？"
        }
    }
}

public enum AutoEndDetector {
    /// 纯函数判定，方便单元测试。
    public static func evaluate(
        points: [RoutePoint],
        currentElapsedSeconds: Int,
        homeCenter: GeoCoordinate?,
        homeRadiusMeters: Double = 120,
        minWalkSecondsBeforeCheck: Int = 300,
        homeStayThresholdSeconds: Double = 480,
        stationaryThresholdSeconds: Double = 600
    ) -> AutoEndDetectionReason? {
        guard currentElapsedSeconds >= minWalkSecondsBeforeCheck, let last = points.last else {
            return nil
        }

        // 1. 先检查是否曾经走出家门外，现在又回到家附近停留超过阈值
        if let homeCenter {
            let lastCoord = GeoCoordinate(latitude: last.latitude, longitude: last.longitude)
            let isCurrentlyHome = GeoMath.distanceMeters(from: homeCenter, to: lastCoord) <= homeRadiusMeters
            let everLeftHome = points.contains { pt in
                GeoMath.distanceMeters(from: homeCenter, to: GeoCoordinate(latitude: pt.latitude, longitude: pt.longitude)) > max(homeRadiusMeters * 1.5, 180)
            }
            if isCurrentlyHome && everLeftHome {
                // 往前找最后一次在家外的时间点
                if let lastOutside = points.last(where: { pt in
                    GeoMath.distanceMeters(from: homeCenter, to: GeoCoordinate(latitude: pt.latitude, longitude: pt.longitude)) > homeRadiusMeters
                }) {
                    let stayed = Double(currentElapsedSeconds) - lastOutside.timestampOffsetSeconds
                    if stayed >= homeStayThresholdSeconds {
                        return .returnedHome(stayedMinutes: max(1, Int(stayed / 60)))
                    }
                }
            }
        }

        // 2. 长时间未产生新位移点（静止超过 10 分钟）
        let idleSeconds = Double(currentElapsedSeconds) - last.timestampOffsetSeconds
        if idleSeconds >= stationaryThresholdSeconds {
            return .stationaryTooLong(minutes: max(1, Int(idleSeconds / 60)))
        }
        return nil
    }
}
