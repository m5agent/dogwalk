import DogWalkCore
import Foundation
import Observation

@MainActor
@Observable
final class AppSettingsStore {
    static let shared = AppSettingsStore()

    private let defaults: UserDefaults

    var selectedDogIDString: String {
        didSet { defaults.set(selectedDogIDString, forKey: Keys.selectedDogID) }
    }

    var homeLatitude: Double? {
        didSet { persistOptionalDouble(homeLatitude, forKey: Keys.homeLat) }
    }

    var homeLongitude: Double? {
        didSet { persistOptionalDouble(homeLongitude, forKey: Keys.homeLon) }
    }

    var homeLabel: String {
        didSet { defaults.set(homeLabel, forKey: Keys.homeLabel) }
    }

    var tripDistanceThresholdKm: Double {
        didSet { defaults.set(tripDistanceThresholdKm, forKey: Keys.tripThresholdKm) }
    }

    var hkWriteMode: HealthKitWorkoutWriteMode {
        didSet { defaults.set(hkWriteMode.rawValue, forKey: Keys.hkWriteMode) }
    }

    var weatherTipEnabled: Bool {
        didSet { defaults.set(weatherTipEnabled, forKey: Keys.weatherTipEnabled) }
    }

    var autoEndGuardEnabled: Bool {
        didSet { defaults.set(autoEndGuardEnabled, forKey: Keys.autoEndGuardEnabled) }
    }

    var uiLayout: AgentUILayoutSpec {
        didSet { persistUILayout() }
    }

    // 提醒配置
    var unwalkedReminderEnabled: Bool {
        didSet { defaults.set(unwalkedReminderEnabled, forKey: Keys.unwalkedEnabled) }
    }
    var unwalkedReminderHour: Int {
        didSet { defaults.set(unwalkedReminderHour, forKey: Keys.unwalkedHour) }
    }
    var unwalkedReminderMinute: Int {
        didSet { defaults.set(unwalkedReminderMinute, forKey: Keys.unwalkedMinute) }
    }
    var poopOverdueReminderEnabled: Bool {
        didSet { defaults.set(poopOverdueReminderEnabled, forKey: Keys.poopEnabled) }
    }
    var poopOverdueHours: Int {
        didSet { defaults.set(poopOverdueHours, forKey: Keys.poopHours) }
    }
    var puppyCapAlertEnabled: Bool {
        didSet { defaults.set(puppyCapAlertEnabled, forKey: Keys.puppyCapAlert) }
    }

    // Agent 开放读取配置
    var agentSyncEnabled: Bool {
        didSet { defaults.set(agentSyncEnabled, forKey: Keys.agentSyncEnabled) }
    }
    var agentFolderBookmark: Data? {
        didSet { defaults.set(agentFolderBookmark, forKey: Keys.agentBookmark) }
    }
    var agentFolderName: String {
        didSet { defaults.set(agentFolderName, forKey: Keys.agentFolderName) }
    }
    var agentLastSyncDate: Date? {
        didSet { defaults.set(agentLastSyncDate, forKey: Keys.agentLastSync) }
    }
    var agentPrivacy: AgentPrivacySettings {
        didSet { persistPrivacySettings() }
    }

    private enum Keys {
        static let selectedDogID = "settings.selectedDogID"
        static let homeLat = "settings.homeLat"
        static let homeLon = "settings.homeLon"
        static let homeLabel = "settings.homeLabel"
        static let tripThresholdKm = "settings.tripThresholdKm"
        static let hkWriteMode = "settings.hkWriteMode"
        static let weatherTipEnabled = "settings.weatherTipEnabled"
        static let autoEndGuardEnabled = "settings.autoEndGuardEnabled"
        static let uiLayout = "settings.uiLayout.v1"
        static let unwalkedEnabled = "settings.unwalkedEnabled"
        static let unwalkedHour = "settings.unwalkedHour"
        static let unwalkedMinute = "settings.unwalkedMinute"
        static let poopEnabled = "settings.poopEnabled"
        static let poopHours = "settings.poopHours"
        static let puppyCapAlert = "settings.puppyCapAlert"
        static let agentSyncEnabled = "settings.agentSyncEnabled"
        static let agentBookmark = "settings.agentBookmark"
        static let agentFolderName = "settings.agentFolderName"
        static let agentLastSync = "settings.agentLastSync"
        static let agentPrivacy = "settings.agentPrivacy"
    }

    init(defaults: UserDefaults? = UserDefaults(suiteName: DogWalkSchema.appGroupID)) {
        let store = defaults ?? .standard
        self.defaults = store

        self.selectedDogIDString = store.string(forKey: Keys.selectedDogID) ?? ""
        self.homeLatitude = store.object(forKey: Keys.homeLat) as? Double
        self.homeLongitude = store.object(forKey: Keys.homeLon) as? Double
        self.homeLabel = store.string(forKey: Keys.homeLabel) ?? ""
        let savedThreshold = store.double(forKey: Keys.tripThresholdKm)
        self.tripDistanceThresholdKm = savedThreshold > 0 ? savedThreshold : 30.0
        self.hkWriteMode = store.string(forKey: Keys.hkWriteMode).flatMap(HealthKitWorkoutWriteMode.init(rawValue:)) ?? .otherProtectVO2
        self.weatherTipEnabled = store.object(forKey: Keys.weatherTipEnabled) as? Bool ?? true
        self.autoEndGuardEnabled = store.object(forKey: Keys.autoEndGuardEnabled) as? Bool ?? true
        if let layoutData = store.data(forKey: Keys.uiLayout),
           let decoded = try? DogWalkJSON.makeDecoder().decode(AgentUILayoutSpec.self, from: layoutData) {
            self.uiLayout = decoded.sanitized()
        } else {
            self.uiLayout = .default
        }

        self.unwalkedReminderEnabled = store.bool(forKey: Keys.unwalkedEnabled)
        self.unwalkedReminderHour = store.object(forKey: Keys.unwalkedHour) as? Int ?? 20
        self.unwalkedReminderMinute = store.object(forKey: Keys.unwalkedMinute) as? Int ?? 0
        self.poopOverdueReminderEnabled = store.bool(forKey: Keys.poopEnabled)
        self.poopOverdueHours = store.object(forKey: Keys.poopHours) as? Int ?? 14
        self.puppyCapAlertEnabled = store.object(forKey: Keys.puppyCapAlert) as? Bool ?? true

        self.agentSyncEnabled = store.bool(forKey: Keys.agentSyncEnabled)
        self.agentFolderBookmark = store.data(forKey: Keys.agentBookmark)
        self.agentFolderName = store.string(forKey: Keys.agentFolderName) ?? ""
        self.agentLastSyncDate = store.object(forKey: Keys.agentLastSync) as? Date

        if let data = store.data(forKey: Keys.agentPrivacy),
           let decoded = try? DogWalkJSON.makeDecoder().decode(AgentPrivacySettings.self, from: data) {
            self.agentPrivacy = decoded
        } else {
            self.agentPrivacy = AgentPrivacySettings()
        }
    }

    var selectedDogID: UUID? {
        get { UUID(uuidString: selectedDogIDString) }
        set { selectedDogIDString = newValue?.uuidString ?? "" }
    }

    var homeCoordinate: GeoCoordinate? {
        guard let lat = homeLatitude, let lon = homeLongitude else { return nil }
        return GeoCoordinate(latitude: lat, longitude: lon)
    }

    var effectiveAgentPrivacy: AgentPrivacySettings {
        var copy = agentPrivacy
        if copy.homeCenter == nil {
            copy.homeCenter = homeCoordinate
        }
        return copy
    }

    func setHome(coordinate: GeoCoordinate, label: String) {
        homeLatitude = coordinate.latitude
        homeLongitude = coordinate.longitude
        homeLabel = label
        var p = agentPrivacy
        p.homeCenter = coordinate
        agentPrivacy = p
    }

    func clearHome() {
        homeLatitude = nil
        homeLongitude = nil
        homeLabel = ""
        var p = agentPrivacy
        p.homeCenter = nil
        agentPrivacy = p
    }

    private func persistOptionalDouble(_ value: Double?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private func persistPrivacySettings() {
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(agentPrivacy) {
            defaults.set(data, forKey: Keys.agentPrivacy)
        }
    }

    private func persistUILayout() {
        if let data = try? DogWalkJSON.makeEncoder(prettyPrinted: false).encode(uiLayout.sanitized()) {
            defaults.set(data, forKey: Keys.uiLayout)
        }
    }

    func resetUILayoutToDefault() {
        uiLayout = .default
    }
}
