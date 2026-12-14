import CoreLocation
import DogWalkCore

extension GeoCoordinate {
    /// 用于在 Apple MapKit（中国大陆高德底图 GCJ-02）上精确绘制大头针、轨迹线与设置相机中心。
    /// 港澳台与海外坐标自动原样透传 WGS-84。
    var mapDisplayCoordinate: CLLocationCoordinate2D {
        let converted = ChinaCoordinateTransform.wgs84ToMapDisplay(self)
        return CLLocationCoordinate2D(latitude: converted.latitude, longitude: converted.longitude)
    }
}

extension RoutePoint {
    var mapDisplayCoordinate: CLLocationCoordinate2D {
        GeoCoordinate(latitude: latitude, longitude: longitude).mapDisplayCoordinate
    }
}

extension CLLocationCoordinate2D {
    /// 将 `CLLocationManager` 返回的 WGS-84 坐标转为 Apple MapKit 展示坐标。
    var wgs84ToMapDisplay: CLLocationCoordinate2D {
        GeoCoordinate(latitude: latitude, longitude: longitude).mapDisplayCoordinate
    }

    /// 将用户在 Apple MapKit 上拖动选点的坐标高精度逆解为标准 WGS-84（用于落盘、到家检测与隐私区计算）。
    var mapDisplayToWGS84: GeoCoordinate {
        ChinaCoordinateTransform.mapDisplayToWGS84(GeoCoordinate(latitude: latitude, longitude: longitude))
    }
}
