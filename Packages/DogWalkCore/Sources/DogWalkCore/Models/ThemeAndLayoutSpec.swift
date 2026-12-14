import Foundation

// MARK: - 1. 内置温馨主题系统

public enum AppThemePreset: String, Codable, CaseIterable, Sendable, Identifiable {
    case sunlitMeadow
    case oatLatte
    case ultraNight
    case sunsetCoast

    public var id: String { rawValue }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self = AppThemePreset(rawValue: raw) ?? .sunlitMeadow
    }

    public var displayName: String {
        switch self {
        case .sunlitMeadow: "暖阳草坪"
        case .oatLatte: "燕麦奶咖"
        case .ultraNight: "星夜 Ultra"
        case .sunsetCoast: "落日海岸"
        }
    }

    public var subtitle: String {
        switch self {
        case .sunlitMeadow: "奶油纸感底色 + 暖松绿与杏橙，温柔清新"
        case .oatLatte: "燕麦奶咖与柔粉点缀的温润手账治愈系"
        case .ultraNight: "深碳钛与国际橙，契合 Apple Watch Ultra"
        case .sunsetCoast: "傍晚余晖珊瑚橙与暮色暖调，适合日落散步"
        }
    }

    public var defaultAccentHex: String {
        switch self {
        case .sunlitMeadow: "#27855B"
        case .oatLatte: "#8F6B50"
        case .ultraNight: "#FF6B2B"
        case .sunsetCoast: "#EB5E4A"
        }
    }

    public var secondaryAccentHex: String {
        switch self {
        case .sunlitMeadow: "#E87A48"
        case .oatLatte: "#DF7C91"
        case .ultraNight: "#34C77B"
        case .sunsetCoast: "#F5A642"
        }
    }

    public var preferredDarkAppearance: Bool? {
        switch self {
        case .sunlitMeadow, .oatLatte: false
        case .ultraNight: true
        case .sunsetCoast: nil
        }
    }
}

public enum CardCornerStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case compact
    case cozy
    case plush

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .compact: "利落（14pt）"
        case .cozy: "温馨圆润（20pt）"
        case .plush: "柔和手账（26pt）"
        }
    }

    public var radius: Double {
        switch self {
        case .compact: 14
        case .cozy: 20
        case .plush: 26
        }
    }
}

// MARK: - 2. 声明式 Agent 友好界面编排规范（安全无执行代码，iPhone + Watch 共用）

public enum PhoneHomeModuleKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case greetingHeader
    case weatherPawTip
    case agentBriefing
    case todayProgressHero
    case quickActions
    case standalonePotty
    case weeklyOverviewMini
    case recentWalks

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .greetingHeader: "温馨时段问候"
        case .weatherPawTip: "气象与地面烫爪微提示"
        case .agentBriefing: "Agent 每日贴士卡"
        case .todayProgressHero: "今日遛狗进度圆环卡"
        case .quickActions: "开始遛狗与随手记按钮"
        case .standalonePotty: "今日在家/阳台排泄记录"
        case .weeklyOverviewMini: "本周遛狗迷你趋势卡"
        case .recentWalks: "遛狗时间线"
        }
    }
}

public struct PhoneHomeModuleConfig: Codable, Hashable, Identifiable, Sendable {
    public var id: String { kind.rawValue }
    public var kind: PhoneHomeModuleKind
    public var enabled: Bool

    public init(kind: PhoneHomeModuleKind, enabled: Bool = true) {
        self.kind = kind
        self.enabled = enabled
    }
}

public enum WatchQuickButtonKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case pee
    case poop
    case social
    case water

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pee: "尿尿"
        case .poop: "便便"
        case .social: "社会化"
        case .water: "喝水"
        }
    }
}

public enum WatchMetricKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case duration
    case distance
    case puppyCap
    case heartRate

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .duration: "遛狗时长"
        case .distance: "步行距离"
        case .puppyCap: "幼犬上限进度"
        case .heartRate: "人端心率"
        }
    }
}

public struct WatchLayoutSpec: Codable, Hashable, Sendable {
    /// 遛狗中默认停留页：0 = 控制屏, 1 = 打点屏, 2 = 状态屏
    public var defaultActivePage: Int
    public var quickButtons: [WatchQuickButtonKind]
    /// 手表「社会化打点」置顶展示的项目名（Agent 可根据未达标项自动动态编排！）
    public var quickSocialTitles: [String]
    public var primaryMetrics: [WatchMetricKind]
    /// 手表待机页的一行简短贴士（可由 Agent 动态更新，如“今天还差 10 分钟”）
    public var idleTipText: String?

    public init(
        defaultActivePage: Int = 1,
        quickButtons: [WatchQuickButtonKind] = [.pee, .poop, .social],
        quickSocialTitles: [String] = SocializationCatalog.watchQuickTitles,
        primaryMetrics: [WatchMetricKind] = [.duration, .distance, .puppyCap],
        idleTipText: String? = nil
    ) {
        self.defaultActivePage = min(max(defaultActivePage, 0), 2)
        self.quickButtons = quickButtons
        self.quickSocialTitles = quickSocialTitles
        self.primaryMetrics = primaryMetrics
        self.idleTipText = idleTipText
    }
}

public struct AgentBriefingCardData: Codable, Hashable, Sendable {
    public var title: String
    public var message: String
    public var badge: String?
    public var updatedBy: String
    public var updatedAt: Date

    public init(
        title: String,
        message: String,
        badge: String? = nil,
        updatedBy: String = "Agent",
        updatedAt: Date = .now
    ) {
        self.title = title
        self.message = message
        self.badge = badge
        self.updatedBy = updatedBy
        self.updatedAt = updatedAt
    }
}

/// 手机 + 手表统一声明式界面布局规范（v1.0）。
/// 既可在 App 内手动调整，也可由用户的 Agent 通过 `dogwalk-mcp` 的 `propose_ui_layout` 提议更新（经用户确认生效）。
public struct AgentUILayoutSpec: Codable, Hashable, Sendable {
    public var schemaVersion: String
    public var theme: AppThemePreset
    public var customAccentHex: String?
    public var cornerStyle: CardCornerStyle
    public var customGreeting: String?
    public var agentBriefing: AgentBriefingCardData?
    public var phoneHomeModules: [PhoneHomeModuleConfig]
    public var watchLayout: WatchLayoutSpec
    public var updatedAt: Date

    public init(
        schemaVersion: String = DogWalkSchema.version,
        theme: AppThemePreset = .sunlitMeadow,
        customAccentHex: String? = nil,
        cornerStyle: CardCornerStyle = .cozy,
        customGreeting: String? = nil,
        agentBriefing: AgentBriefingCardData? = nil,
        phoneHomeModules: [PhoneHomeModuleConfig] = AgentUILayoutSpec.defaultPhoneModules,
        watchLayout: WatchLayoutSpec = WatchLayoutSpec(),
        updatedAt: Date = .now
    ) {
        self.schemaVersion = schemaVersion
        self.theme = theme
        self.customAccentHex = customAccentHex
        self.cornerStyle = cornerStyle
        self.customGreeting = customGreeting
        self.agentBriefing = agentBriefing
        self.phoneHomeModules = phoneHomeModules
        self.watchLayout = watchLayout
        self.updatedAt = updatedAt
    }

    public static let defaultPhoneModules: [PhoneHomeModuleConfig] = [
        .init(kind: .greetingHeader, enabled: true),
        .init(kind: .weatherPawTip, enabled: true),
        .init(kind: .agentBriefing, enabled: true),
        .init(kind: .todayProgressHero, enabled: true),
        .init(kind: .quickActions, enabled: true),
        .init(kind: .standalonePotty, enabled: true),
        .init(kind: .weeklyOverviewMini, enabled: true),
        .init(kind: .recentWalks, enabled: true)
    ]

    public static let `default` = AgentUILayoutSpec()

    /// 补齐新增模块并清理重复项，保证外部 Agent 传入部分列表时不会丢核心卡片。
    public func sanitized() -> AgentUILayoutSpec {
        var copy = self
        var seen = Set<PhoneHomeModuleKind>()
        var normalized: [PhoneHomeModuleConfig] = []
        for item in copy.phoneHomeModules where !seen.contains(item.kind) {
            seen.insert(item.kind)
            normalized.append(item)
        }
        for fallback in Self.defaultPhoneModules where !seen.contains(fallback.kind) {
            normalized.append(fallback)
        }
        copy.phoneHomeModules = normalized
        if copy.watchLayout.quickButtons.isEmpty {
            copy.watchLayout.quickButtons = [.pee, .poop, .social]
        }
        if copy.watchLayout.quickSocialTitles.isEmpty {
            copy.watchLayout.quickSocialTitles = SocializationCatalog.watchQuickTitles
        }
        copy.watchLayout.defaultActivePage = min(max(copy.watchLayout.defaultActivePage, 0), 2)
        return copy
    }
}

// MARK: - 3. Apple 健康训练写入模式（护 VO2 Max 开关）

public enum HealthKitWorkoutWriteMode: String, Codable, CaseIterable, Sendable, Identifiable {
    case otherProtectVO2
    case outdoorWalking
    case localOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .otherProtectVO2: "其他体能训练 · 护 VO2 Max（推荐）"
        case .outdoorWalking: "户外步行（计入步速与有氧适能）"
        case .localOnly: "仅本机保存，不写入 Apple 健康"
        }
    }

    public var shortName: String {
        switch self {
        case .otherProtectVO2: "护 VO2 Max（其他训练）"
        case .outdoorWalking: "户外步行"
        case .localOnly: "不写 Apple 健康"
        }
    }

    public var explanation: String {
        switch self {
        case .otherProtectVO2:
            "写入 Apple 健康的「其他」训练：照常闭合活动圆环、记录心率与 GPS 路线，但避免狗狗走走停停闻草皮拉低主人的有氧适能（VO2 Max）和步行配速。"
        case .outdoorWalking:
            "写入 Apple 健康的「户外步行」：适合快走遛狗或希望合并统计所有户外步行配速的场景。"
        case .localOnly:
            "完全不写入 Apple 健康，所有轨迹与数据仅保留在「带狗去」本机数据库。"
        }
    }
}
