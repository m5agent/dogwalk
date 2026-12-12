import Foundation

enum Format {
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60

        if hours > 0 {
            return "\(hours) 小时 \(minutes) 分"
        }
        if minutes > 0 {
            return "\(minutes) 分钟"
        }
        return "\(total) 秒"
    }

    static func distance(_ meters: Double) -> String {
        guard meters.isFinite, meters > 0 else { return "—" }
        if meters >= 1000 {
            return String(format: "%.2f 公里", meters / 1000)
        }
        return String(format: "%.0f 米", meters)
    }

    static func energy(_ kilocalories: Double) -> String {
        guard kilocalories.isFinite, kilocalories > 0 else { return "—" }
        return String(format: "%.0f 千卡", kilocalories)
    }

    static func heartRate(_ beatsPerMinute: Double) -> String {
        guard beatsPerMinute.isFinite, beatsPerMinute > 0 else { return "—" }
        return String(format: "%.0f 次/分", beatsPerMinute)
    }

    static func pace(distanceMeters: Double, duration: TimeInterval) -> String {
        guard distanceMeters > 0, duration > 0 else { return "—" }
        let secondsPerKilometer = duration / (distanceMeters / 1000)
        let minutes = Int(secondsPerKilometer) / 60
        let seconds = Int(secondsPerKilometer) % 60
        return String(format: "%d'%02d\" / 公里", minutes, seconds)
    }
}
