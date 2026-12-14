import DogWalkCore
import Foundation
import UserNotifications

@MainActor
final class ReminderService {
    static let shared = ReminderService()

    private enum Identifier {
        static let dailyUnwalked = "com.yunxuanwu.dogwalk.reminder.unwalked"
        static let poopOverdue = "com.yunxuanwu.dogwalk.reminder.poopOverdue"
        static let puppyCap = "com.yunxuanwu.dogwalk.reminder.puppyCap"
        static let autoEnd = "com.yunxuanwu.dogwalk.reminder.autoEnd"
    }

    func requestPermissionIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional {
            return true
        }
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    func rescheduleAll(
        settings: AppSettingsStore,
        dogName: String,
        walkedToday: Bool,
        lastPoopDate: Date?
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Identifier.dailyUnwalked, Identifier.poopOverdue])

        let granted = await requestPermissionIfNeeded()
        guard granted else { return }

        // 1. 每日未遛提醒：若今天还没遛，定在今天指定时刻；今天已遛则定在明天。
        if settings.unwalkedReminderEnabled {
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: .now)
            comps.hour = settings.unwalkedReminderHour
            comps.minute = settings.unwalkedReminderMinute
            if var target = Calendar.current.date(from: comps) {
                if walkedToday || target <= .now {
                    target = Calendar.current.date(byAdding: .day, value: 1, to: target) ?? target
                }
                let triggerComps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: target)
                let content = UNMutableNotificationContent()
                content.title = "今天还没带 \(dogName) 遛弯"
                content.body = "记得出门走一圈，或在「带狗去」里记录今天的外出。"
                content.sound = .default
                let req = UNNotificationRequest(
                    identifier: Identifier.dailyUnwalked,
                    content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: triggerComps, repeats: false)
                )
                try? await center.add(req)
            }
        }

        // 2. 距上次便便过久提醒
        if settings.poopOverdueReminderEnabled, let lastPoopDate {
            let fireDate = lastPoopDate.addingTimeInterval(Double(settings.poopOverdueHours) * 3600)
            if fireDate > .now {
                let interval = max(60, fireDate.timeIntervalSinceNow)
                let content = UNMutableNotificationContent()
                content.title = "\(dogName) 已经 \(settings.poopOverdueHours) 小时没记便便了"
                content.body = "如果已经拉过，可以点一下控制中心或快捷指令补记一笔。"
                content.sound = .default
                let req = UNNotificationRequest(
                    identifier: Identifier.poopOverdue,
                    content: content,
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
                )
                try? await center.add(req)
            }
        }
    }

    func sendPuppyCapReachedNotification(dogName: String, capMinutes: Int) async {
        let granted = await requestPermissionIfNeeded()
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(dogName) 已达到幼犬单次建议时长（\(capMinutes) 分钟）"
        content.body = "幼犬骨骼尚未完全闭合，建议适时返程休息。"
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: Identifier.puppyCap,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(req)
    }

    func sendAutoEndSuggestionNotification(reason: AutoEndDetectionReason) async {
        let granted = await requestPermissionIfNeeded()
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "看起来已经到家了？"
        content.body = reason.message
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: Identifier.autoEnd,
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(req)
    }
}
