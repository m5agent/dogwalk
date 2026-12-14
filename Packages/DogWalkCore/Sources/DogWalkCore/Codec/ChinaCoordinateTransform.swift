import Foundation

/// 中国大陆 Apple MapKit（高德底图 GCJ-02）与国际标准 GPS（WGS-84）互转工具。
///
/// 架构原则：
/// - 数据库存储、HealthKit、GPX 导出、距离计算、自动到家判断、隐私区脱敏全链路统一使用 **WGS-84**。
/// - 仅在把坐标渲染到中国大陆 Apple MapKit 视图（`Annotation` / `MapPolyline` / 相机中心）时调用 `wgs84ToMapDisplay(_:)`；
/// - 仅在从中国大陆 Apple MapKit 视图手工选点（如地图拖点标「家」）落盘时调用 `mapDisplayToWGS84(_:)` 还原为标准 WGS-84。
public enum ChinaCoordinateTransform {
    private static let a: Double = 6_378_245.0
    private static let ee: Double = 0.00669342162296594323

    /// 判断坐标是否位于使用 GCJ-02 底图的中国大陆境内（排除海外以及使用 WGS-84 底图的台湾、香港、澳门）。
    public static func isInMainlandChina(_ coord: GeoCoordinate) -> Bool {
        guard coord.isValid else { return false }
        let lat = coord.latitude
        let lon = coord.longitude

        // 中国大陆大致外包框
        guard lat >= 18.1 && lat <= 53.6 && lon >= 73.5 && lon <= 135.1 else {
            return false
        }
        // 排除台湾本岛及周边离岛（Apple Maps 使用 WGS-84）
        if lat >= 21.8 && lat <= 25.5 && lon >= 119.3 && lon <= 122.2 {
            return false
        }
        // 排除香港特别行政区（深圳蛇口 >=22.47°N、福田/罗湖 >=22.52°N 保持为中国大陆）
        if lat >= 22.13 && lat < 22.465 && lon >= 113.82 && lon <= 114.05 {
            return false
        }
        if lat >= 22.13 && lat < 22.515 && lon > 114.05 && lon <= 114.46 {
            return false
        }
        // 排除澳门特别行政区
        if lat >= 22.10 && lat <= 22.215 && lon >= 113.52 && lon <= 113.60 {
            return false
        }
        return true
    }

    /// WGS-84 -> GCJ-02（供中国大陆 Apple MapKit 高德底图准确显示轨迹与大头针，与系统蓝/绿点完全重合）。
    public static func wgs84ToMapDisplay(_ coord: GeoCoordinate) -> GeoCoordinate {
        guard isInMainlandChina(coord) else { return coord }
        let (dLat, dLon) = offset(lat: coord.latitude, lon: coord.longitude)
        return GeoCoordinate(latitude: coord.latitude + dLat, longitude: coord.longitude + dLon)
    }

    /// GCJ-02 -> WGS-84（供地图拖动选点落盘为标准 WGS-84；采用高精度迭代逆解，误差 < 1 厘米）。
    public static func mapDisplayToWGS84(_ coord: GeoCoordinate) -> GeoCoordinate {
        guard isInMainlandChina(coord) else { return coord }
        var wgsLat = coord.latitude
        var wgsLon = coord.longitude
        for _ in 0..<8 {
            let (dLat, dLon) = offset(lat: wgsLat, lon: wgsLon)
            let estLat = wgsLat + dLat
            let estLon = wgsLon + dLon
            let errLat = estLat - coord.latitude
            let errLon = estLon - coord.longitude
            wgsLat -= errLat
            wgsLon -= errLon
            if abs(errLat) < 1e-8 && abs(errLon) < 1e-8 {
                break
            }
        }
        return GeoCoordinate(latitude: wgsLat, longitude: wgsLon)
    }

    private static func offset(lat: Double, lon: Double) -> (Double, Double) {
        var dLat = transformLat(x: lon - 105.0, y: lat - 35.0)
        var dLon = transformLon(x: lon - 105.0, y: lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1.0 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        dLat = (dLat * 180.0) / ((a * (1.0 - ee)) / (magic * sqrtMagic) * .pi)
        dLon = (dLon * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return (dLat, dLon)
    }

    private static func transformLat(x: Double, y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLon(x: Double, y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }
}
