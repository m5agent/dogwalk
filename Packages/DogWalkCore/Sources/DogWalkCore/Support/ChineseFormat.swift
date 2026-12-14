import Foundation

/// 全界面锁定 zh_CN 与公历的统一中文格式化入口，避免英文系统语言下回落英文日期；
/// 使用线程安全的值类型 FormatStyle 避免高频渲染重复创建 DateFormatter。
public enum ChineseFormat {
    public static let locale = Locale(identifier: "zh_CN")
    public static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = locale
        return cal
    }

    public static func dateTime(_ date: Date) -> String {
        let comps = calendar.dateComponents([.month, .day, .hour, .minute], from: date)
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        let h = comps.hour ?? 0
        let min = comps.minute ?? 0
        return String(format: "%d月%d日 %02d:%02d", locale: posixLocale, m, d, h, min)
    }

    public static func fullDate(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%d年%d月%d日", locale: posixLocale, comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    public static func shortMonthDay(_ date: Date) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1)/\(comps.day ?? 1)"
    }

    public static func timeOnly(_ date: Date) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", locale: posixLocale, comps.hour ?? 0, comps.minute ?? 0)
    }

    public static func dayKey(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", locale: posixLocale, comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    public static func yearMonthPath(_ date: Date) -> String {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d/%02d", locale: posixLocale, comps.year ?? 2026, comps.month ?? 1)
    }

    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return "\(hours)小时\(minutes)分"
        }
        if minutes > 0 {
            return secs > 0 && minutes < 10 ? "\(minutes)分\(secs)秒" : "\(minutes)分钟"
        }
        return "\(secs)秒"
    }

    public static func clockTimer(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", locale: posixLocale, h, m, s)
        }
        return String(format: "%02d:%02d", locale: posixLocale, m, s)
    }

    public static func distance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.2f 公里", locale: posixLocale, meters / 1000)
        }
        return "\(Int(meters.rounded())) 米"
    }

    public static func pace(distanceMeters: Double, durationSeconds: TimeInterval) -> String {
        guard distanceMeters >= 50, durationSeconds > 0 else { return "—" }
        let secondsPerKm = durationSeconds / (distanceMeters / 1000.0)
        guard secondsPerKm.isFinite, secondsPerKm < 7200 else { return "—" }
        let m = Int(secondsPerKm) / 60
        let s = Int(secondsPerKm) % 60
        return String(format: "%d'%02d\" /公里", locale: posixLocale, m, s)
    }

    public static func heartRate(_ bpm: Double) -> String {
        "\(Int(bpm.rounded())) 次/分"
    }

    public static func weight(_ kg: Double) -> String {
        String(format: "%.2f kg", locale: posixLocale, kg)
    }

    public static func elapsedSince(_ date: Date, reference: Date = .now) -> String {
        let diff = max(0, Int(reference.timeIntervalSince(date)))
        let hours = diff / 3600
        let minutes = (diff % 3600) / 60
        if hours >= 24 {
            let days = hours / 24
            let remH = hours % 24
            return remH == 0 ? "\(days) 天前" : "\(days) 天 \(remH) 小时前"
        }
        if hours > 0 {
            return minutes == 0 ? "\(hours) 小时前" : "\(hours) 小时 \(minutes) 分前"
        }
        if minutes > 0 {
            return "\(minutes) 分钟前"
        }
        return "刚刚"
    }
}
