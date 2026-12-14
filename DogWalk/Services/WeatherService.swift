import CoreLocation
import DogWalkCore
import Foundation
import Observation

/// 轻量出门气象与烫爪风险查询服务（使用免注册 Open-Meteo 实时天气接口，30 分钟本地缓存，可随时关闭）。
@MainActor
@Observable
final class WeatherService {
    static let shared = WeatherService()

    var snapshot: WalkWeatherSnapshot?
    var advice: PawHeatAdvice?
    var isLoading = false
    var lastError: String?

    private var lastCoordinate: GeoCoordinate?

    private struct OpenMeteoResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let relative_humidity_2m: Int
            let weather_code: Int
            let is_day: Int
        }
        let current: Current
    }

    func refreshIfNeeded(coordinate: GeoCoordinate?, label: String? = nil, force: Bool = false) async {
        guard AppSettingsStore.shared.weatherTipEnabled else {
            snapshot = nil
            advice = nil
            return
        }
        guard let coordinate else { return }

        if !force, let existing = snapshot,
           Date().timeIntervalSince(existing.fetchedAt) < 1800,
           let prev = lastCoordinate,
           GeoMath.distanceMeters(from: prev, to: coordinate) < 3000 {
            return
        }

        isLoading = true
        defer { isLoading = false }

        let urlStr = String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day&timezone=auto",
            coordinate.latitude, coordinate.longitude
        )
        guard let url = URL(string: urlStr) else { return }

        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 8
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                lastError = "气象服务暂不可用"
                return
            }
            let decoded = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
            let snap = WalkWeatherSnapshot(
                temperatureC: decoded.current.temperature_2m,
                apparentTemperatureC: decoded.current.apparent_temperature,
                relativeHumidity: decoded.current.relative_humidity_2m,
                weatherCode: decoded.current.weather_code,
                isDaylight: decoded.current.is_day == 1,
                fetchedAt: .now,
                locationLabel: label
            )
            snapshot = snap
            advice = PawHeatAdvisor.evaluate(snap)
            lastCoordinate = coordinate
            lastError = nil
        } catch {
            lastError = "离线或网络不可用，暂不显示气温建议"
        }
    }
}
