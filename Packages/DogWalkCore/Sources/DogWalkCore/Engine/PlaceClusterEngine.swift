import Foundation

public struct PlaceCluster: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var city: String?
    public var centroid: GeoCoordinate
    public var walkIDs: [UUID]
    public var visitCount: Int { walkIDs.count }
    public var lastVisited: Date
    public var totalActiveSeconds: Int
    public var totalDistanceMeters: Double

    public init(
        id: String,
        title: String,
        city: String?,
        centroid: GeoCoordinate,
        walkIDs: [UUID],
        lastVisited: Date,
        totalActiveSeconds: Int,
        totalDistanceMeters: Double
    ) {
        self.id = id
        self.title = title
        self.city = city
        self.centroid = centroid
        self.walkIDs = walkIDs
        self.lastVisited = lastVisited
        self.totalActiveSeconds = totalActiveSeconds
        self.totalDistanceMeters = totalDistanceMeters
    }
}

public struct TripSuggestion: Identifiable, Equatable, Sendable {
    public var id: UUID { primaryWalkID }
    public let primaryWalkID: UUID
    public let suggestedTitle: String
    public let city: String?
    public let startDate: Date
    public let endDate: Date
    public let distanceFromHomeKm: Double
    public let matchingWalkIDs: [UUID]
}

public enum PlaceClusterEngine {
    /// 将所有有坐标的遛狗记录按中心点距离（默认 400 m）聚合成常去地点。
    public static func cluster(
        walks: [WalkRecordDTO],
        radiusMeters: Double = 400
    ) -> [PlaceCluster] {
        struct WorkingCluster {
            var title: String
            var city: String?
            var latSum: Double
            var lonSum: Double
            var count: Int
            var walkIDs: [UUID]
            var lastVisited: Date
            var totalActiveSeconds: Int
            var totalDistanceMeters: Double

            var centroid: GeoCoordinate {
                GeoCoordinate(latitude: latSum / Double(count), longitude: lonSum / Double(count))
            }
        }

        var working: [WorkingCluster] = []
        let sorted = walks.sorted { $0.startDate > $1.startDate }

        for walk in sorted {
            guard let center = GeoMath.centroid(for: walk.points) else { continue }
            if let idx = working.firstIndex(where: { GeoMath.distanceMeters(from: $0.centroid, to: center) <= radiusMeters }) {
                working[idx].latSum += center.latitude
                working[idx].lonSum += center.longitude
                working[idx].count += 1
                working[idx].walkIDs.append(walk.id)
                working[idx].lastVisited = max(working[idx].lastVisited, walk.startDate)
                working[idx].totalActiveSeconds += walk.activeSeconds
                working[idx].totalDistanceMeters += walk.distanceMeters
                if working[idx].title == "未命名地点", let name = walk.placeName, !name.isEmpty {
                    working[idx].title = name
                }
                if working[idx].city == nil, let city = walk.cityName, !city.isEmpty {
                    working[idx].city = city
                }
            } else {
                let fallbackTitle = (walk.placeName?.isEmpty == false ? walk.placeName! : nil)
                    ?? (walk.cityName?.isEmpty == false ? walk.cityName! : nil)
                    ?? "未命名地点"
                working.append(WorkingCluster(
                    title: fallbackTitle,
                    city: walk.cityName,
                    latSum: center.latitude,
                    lonSum: center.longitude,
                    count: 1,
                    walkIDs: [walk.id],
                    lastVisited: walk.startDate,
                    totalActiveSeconds: walk.activeSeconds,
                    totalDistanceMeters: walk.distanceMeters
                ))
            }
        }

        return working
            .map { cluster in
                let c = cluster.centroid
                let id = String(format: "%.3f_%.3f", c.latitude, c.longitude)
                return PlaceCluster(
                    id: id,
                    title: cluster.title,
                    city: cluster.city,
                    centroid: c,
                    walkIDs: cluster.walkIDs,
                    lastVisited: cluster.lastVisited,
                    totalActiveSeconds: cluster.totalActiveSeconds,
                    totalDistanceMeters: cluster.totalDistanceMeters
                )
            }
            .sorted {
                if $0.visitCount != $1.visitCount { return $0.visitCount > $1.visitCount }
                return $0.lastVisited > $1.lastVisited
            }
    }

    /// 离家超过阈值（默认 30 km）且尚未归属任何旅行时，自动聚合相近日期的外出遛狗生成旅行建议。
    public static func detectTripSuggestions(
        walks: [WalkRecordDTO],
        existingTrips: [TripDTO],
        homeCenter: GeoCoordinate?,
        thresholdKm: Double = 30.0
    ) -> [TripSuggestion] {
        guard let homeCenter else { return [] }
        let assignedWalkIDs = Set(existingTrips.flatMap(\.walkIDs))
        let thresholdMeters = thresholdKm * 1000.0

        let farWalks: [(walk: WalkRecordDTO, distKm: Double)] = walks
            .filter { !assignedWalkIDs.contains($0.id) }
            .compactMap { walk in
                guard let coord = walk.points.first.map({ GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) })
                    ?? GeoMath.centroid(for: walk.points) else { return nil }
                let dist = GeoMath.distanceMeters(from: homeCenter, to: coord)
                guard dist >= thresholdMeters else { return nil }
                return (walk, dist / 1000.0)
            }
            .sorted { $0.walk.startDate < $1.walk.startDate }

        guard !farWalks.isEmpty else { return [] }

        var groups: [[(walk: WalkRecordDTO, distKm: Double)]] = []
        for item in farWalks {
            if var last = groups.last, let prev = last.last,
               item.walk.startDate.timeIntervalSince(prev.walk.endDate) <= 48 * 3600 {
                last.append(item)
                groups[groups.count - 1] = last
            } else {
                groups.append([item])
            }
        }

        return groups.map { group in
            let first = group[0].walk
            let last = group[group.count - 1].walk
            let maxDist = group.map(\.distKm).max() ?? thresholdKm
            let city = group.compactMap { $0.walk.cityName?.isEmpty == false ? $0.walk.cityName : nil }.first
            let place = group.compactMap { $0.walk.placeName?.isEmpty == false ? $0.walk.placeName : nil }.first
            let dest = city ?? place ?? "远途出行"
            return TripSuggestion(
                primaryWalkID: first.id,
                suggestedTitle: "\(dest)之旅",
                city: city,
                startDate: first.startDate,
                endDate: last.endDate,
                distanceFromHomeKm: maxDist,
                matchingWalkIDs: group.map(\.walk.id)
            )
        }.reversed()
    }
}
