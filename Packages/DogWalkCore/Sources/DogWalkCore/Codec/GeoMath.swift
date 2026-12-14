import Foundation

public enum GeoMath {
    private static let earthRadiusMeters = 6_371_000.0

    public static func distanceMeters(from a: GeoCoordinate, to b: GeoCoordinate) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLat = (b.latitude - a.latitude) * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180

        let sinLat = sin(dLat / 2)
        let sinLon = sin(dLon / 2)
        let h = sinLat * sinLat + cos(lat1) * cos(lat2) * sinLon * sinLon
        let c = 2 * atan2(sqrt(h), sqrt(max(0, 1 - h)))
        return earthRadiusMeters * c
    }

    public static func totalDistanceMeters(points: [RoutePoint]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for idx in 1..<points.count {
            let p0 = points[idx - 1]
            let p1 = points[idx]
            let prev = GeoCoordinate(latitude: p0.latitude, longitude: p0.longitude)
            let curr = GeoCoordinate(latitude: p1.latitude, longitude: p1.longitude)
            let seg = distanceMeters(from: prev, to: curr)
            let dt = p1.timestampOffsetSeconds - p0.timestampOffsetSeconds
            // 按合理步行/跑步瞬时速度过滤定位漂移尖刺（< 15 m/s 即 54 km/h）
            let maxPlausible = dt > 0 ? max(120, dt * 15.0) : 500.0
            if seg <= maxPlausible {
                total += seg
            }
        }
        return total
    }

    public static func bounds(for points: [RoutePoint]) -> GeoBounds? {
        guard let first = points.first else { return nil }
        var minLat = first.latitude
        var maxLat = first.latitude
        var minLon = first.longitude
        var maxLon = first.longitude
        for p in points.dropFirst() {
            minLat = min(minLat, p.latitude)
            maxLat = max(maxLat, p.latitude)
            minLon = min(minLon, p.longitude)
            maxLon = max(maxLon, p.longitude)
        }
        return GeoBounds(minLat: minLat, maxLat: maxLat, minLon: minLon, maxLon: maxLon)
    }

    public static func centroid(for points: [RoutePoint]) -> GeoCoordinate? {
        guard !points.isEmpty else { return nil }
        let sumLat = points.reduce(0.0) { $0 + $1.latitude }
        let sumLon = points.reduce(0.0) { $0 + $1.longitude }
        return GeoCoordinate(
            latitude: sumLat / Double(points.count),
            longitude: sumLon / Double(points.count)
        )
    }

    /// 轻量抽稀：按最小距离与时间间隔过滤冗余点，保留起终点。
    public static func thin(
        points: [RoutePoint],
        minDistanceMeters: Double = 4.0,
        minIntervalSeconds: Double = 2.0
    ) -> [RoutePoint] {
        guard points.count > 2 else { return points }
        var result: [RoutePoint] = [points[0]]
        for idx in 1..<(points.count - 1) {
            let candidate = points[idx]
            let last = result[result.count - 1]
            let dist = distanceMeters(
                from: GeoCoordinate(latitude: last.latitude, longitude: last.longitude),
                to: GeoCoordinate(latitude: candidate.latitude, longitude: candidate.longitude)
            )
            let dt = candidate.timestampOffsetSeconds - last.timestampOffsetSeconds
            if dist >= minDistanceMeters || dt >= minIntervalSeconds * 5 {
                result.append(candidate)
            }
        }
        if let tail = points.last {
            result.append(tail)
        }
        return result
    }
}

/// RouteTrack 二进制编解码：先用 JSON 紧凑数组压缩存储（后续可无损切换 zlib/delta）。
public enum RouteCodec {
    private struct PackedPoint: Codable {
        let t: Double
        let la: Double
        let lo: Double
        let ac: Double
        let al: Double?
    }

    public static func encode(_ points: [RoutePoint]) -> Data {
        let packed = points.map {
            PackedPoint(
                t: ($0.timestampOffsetSeconds * 10).rounded() / 10,
                la: ($0.latitude * 1_000_000).rounded() / 1_000_000,
                lo: ($0.longitude * 1_000_000).rounded() / 1_000_000,
                ac: $0.horizontalAccuracy.rounded(),
                al: $0.altitude.map { ($0 * 10).rounded() / 10 }
            )
        }
        return (try? JSONEncoder().encode(packed)) ?? Data()
    }

    public static func decode(_ data: Data) -> [RoutePoint] {
        guard !data.isEmpty, let packed = try? JSONDecoder().decode([PackedPoint].self, from: data) else {
            return []
        }
        return packed.map {
            RoutePoint(
                timestampOffsetSeconds: $0.t,
                latitude: $0.la,
                longitude: $0.lo,
                horizontalAccuracy: $0.ac,
                altitude: $0.al
            )
        }
    }
}
