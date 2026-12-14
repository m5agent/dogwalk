import DogWalkCore
import Foundation
import SwiftData

@Model
final class DogEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var breed: String
    var birthday: Date?
    var energyLevelRaw: String
    var customDailyGoalMinutes: Int?
    var customPuppyCapMinutes: Int?
    var avatarData: Data?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        breed: String = "",
        birthday: Date? = nil,
        energyLevel: EnergyLevel = .high,
        customDailyGoalMinutes: Int? = nil,
        customPuppyCapMinutes: Int? = nil,
        avatarData: Data? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.breed = breed
        self.birthday = birthday
        self.energyLevelRaw = energyLevel.rawValue
        self.customDailyGoalMinutes = customDailyGoalMinutes
        self.customPuppyCapMinutes = customPuppyCapMinutes
        self.avatarData = avatarData
        self.createdAt = createdAt
    }

    var energyLevel: EnergyLevel {
        get { EnergyLevel(rawValue: energyLevelRaw) ?? .high }
        set { energyLevelRaw = newValue.rawValue }
    }

    func toDTO() -> DogProfileDTO {
        DogProfileDTO(
            id: id,
            name: name,
            breed: breed,
            birthday: birthday,
            energyLevel: energyLevel,
            customDailyGoalMinutes: customDailyGoalMinutes,
            customPuppyCapMinutes: customPuppyCapMinutes
        )
    }
}

@Model
final class WalkerEntity {
    @Attribute(.unique) var id: UUID
    var name: String
    var isMe: Bool
    var createdAt: Date

    init(id: UUID = UUID(), name: String, isMe: Bool = false, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.isMe = isMe
        self.createdAt = createdAt
    }

    func toDTO() -> WalkerDTO {
        WalkerDTO(id: id, name: name, isMe: isMe)
    }
}

@Model
final class WalkEntity {
    @Attribute(.unique) var id: UUID
    var startDate: Date
    var endDate: Date
    var activeSeconds: Int
    var distanceMeters: Double
    var averageHeartRate: Double?
    var sourceRaw: String
    var walkerID: UUID?
    var walkerName: String
    var hkWorkoutID: UUID?
    var dogIDs: [UUID]
    var tripID: UUID?
    var placeName: String?
    var cityName: String?
    var note: String?
    var photoAssetIDs: [String] = []
    @Attribute(.externalStorage) var inlinePhotoDatas: [Data] = []
    @Attribute(.externalStorage) var encodedRouteData: Data
    var minLat: Double?
    var maxLat: Double?
    var minLon: Double?
    var maxLon: Double?
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        startDate: Date,
        endDate: Date,
        activeSeconds: Int,
        distanceMeters: Double,
        averageHeartRate: Double? = nil,
        source: WalkSource,
        walkerID: UUID? = nil,
        walkerName: String = "我",
        hkWorkoutID: UUID? = nil,
        dogIDs: [UUID] = [],
        tripID: UUID? = nil,
        placeName: String? = nil,
        cityName: String? = nil,
        note: String? = nil,
        points: [RoutePoint] = [],
        updatedAt: Date = .now
    ) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.activeSeconds = activeSeconds
        self.distanceMeters = distanceMeters
        self.averageHeartRate = averageHeartRate
        self.sourceRaw = source.rawValue
        self.walkerID = walkerID
        self.walkerName = walkerName
        self.hkWorkoutID = hkWorkoutID
        self.dogIDs = dogIDs
        self.tripID = tripID
        self.placeName = placeName
        self.cityName = cityName
        self.note = note
        self.encodedRouteData = RouteCodec.encode(points)
        if let bounds = GeoMath.bounds(for: points) {
            self.minLat = bounds.minLat
            self.maxLat = bounds.maxLat
            self.minLon = bounds.minLon
            self.maxLon = bounds.maxLon
        }
        self.updatedAt = updatedAt
    }

    var source: WalkSource {
        get { WalkSource(rawValue: sourceRaw) ?? .phone }
        set { sourceRaw = newValue.rawValue }
    }

    var routePoints: [RoutePoint] {
        RouteCodec.decode(encodedRouteData)
    }

    func updateRoute(_ points: [RoutePoint]) {
        encodedRouteData = RouteCodec.encode(points)
        if let bounds = GeoMath.bounds(for: points) {
            minLat = bounds.minLat
            maxLat = bounds.maxLat
            minLon = bounds.minLon
            maxLon = bounds.maxLon
        } else {
            minLat = nil
            maxLat = nil
            minLon = nil
            maxLon = nil
        }
    }

    func toDTO(events: [WalkEventDTO] = []) -> WalkRecordDTO {
        WalkRecordDTO(
            id: id,
            startDate: startDate,
            endDate: endDate,
            activeSeconds: activeSeconds,
            distanceMeters: distanceMeters,
            averageHeartRate: averageHeartRate,
            source: source,
            walkerID: walkerID,
            walkerName: walkerName,
            hkWorkoutID: hkWorkoutID,
            dogIDs: dogIDs,
            placeName: placeName,
            cityName: cityName,
            note: note,
            events: events,
            points: routePoints,
            updatedAt: updatedAt
        )
    }
}

@Model
final class WalkEventEntity {
    @Attribute(.unique) var id: UUID
    /// 可空：遛狗中打点关联 walkID；在家/阳台随手记或快捷指令独立打点为空。
    var walkID: UUID?
    var typeRaw: String
    var timestamp: Date
    var latitude: Double?
    var longitude: Double?
    var stoolScore: Int?
    var dogID: UUID?
    var socialItemID: UUID?
    var reactionRaw: String?
    var note: String?

    init(
        id: UUID = UUID(),
        walkID: UUID? = nil,
        type: WalkEventType,
        timestamp: Date = .now,
        latitude: Double? = nil,
        longitude: Double? = nil,
        stoolScore: Int? = nil,
        dogID: UUID? = nil,
        socialItemID: UUID? = nil,
        reaction: SocialReaction? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.walkID = walkID
        self.typeRaw = type.rawValue
        self.timestamp = timestamp
        self.latitude = latitude
        self.longitude = longitude
        self.stoolScore = stoolScore
        self.dogID = dogID
        self.socialItemID = socialItemID
        self.reactionRaw = reaction?.rawValue
        self.note = note
    }

    var type: WalkEventType {
        get { WalkEventType(rawValue: typeRaw) ?? .note }
        set { typeRaw = newValue.rawValue }
    }

    var reaction: SocialReaction? {
        get { reactionRaw.flatMap { SocialReaction(rawValue: $0) } }
        set { reactionRaw = newValue?.rawValue }
    }

    func toDTO() -> WalkEventDTO {
        WalkEventDTO(
            id: id,
            walkID: walkID,
            type: type,
            timestamp: timestamp,
            latitude: latitude,
            longitude: longitude,
            stoolScore: stoolScore,
            dogID: dogID,
            socialItemID: socialItemID,
            reaction: reaction,
            note: note
        )
    }
}

@Model
final class TripEntity {
    @Attribute(.unique) var id: UUID
    var title: String
    var startDate: Date
    var endDate: Date
    var city: String?
    var coverAssetID: String?
    var note: String?
    var walkIDs: [UUID]
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        startDate: Date,
        endDate: Date,
        city: String? = nil,
        coverAssetID: String? = nil,
        note: String? = nil,
        walkIDs: [UUID] = [],
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.city = city
        self.coverAssetID = coverAssetID
        self.note = note
        self.walkIDs = walkIDs
        self.updatedAt = updatedAt
    }

    func toDTO(entries: [TripEntryDTO] = []) -> TripDTO {
        TripDTO(
            id: id,
            title: title,
            startDate: startDate,
            endDate: endDate,
            city: city,
            coverAssetID: coverAssetID,
            note: note,
            walkIDs: walkIDs,
            entries: entries,
            updatedAt: updatedAt
        )
    }
}

@Model
final class TripEntryEntity {
    @Attribute(.unique) var id: UUID
    var tripID: UUID
    var day: Date
    var text: String
    var photoAssetIDs: [String]
    /// 备选本地缩略图二进制（PhotosPicker 选中后无须完整相册权限即可展示）。
    @Attribute(.externalStorage) var inlinePhotoDatas: [Data]

    init(
        id: UUID = UUID(),
        tripID: UUID,
        day: Date = .now,
        text: String = "",
        photoAssetIDs: [String] = [],
        inlinePhotoDatas: [Data] = []
    ) {
        self.id = id
        self.tripID = tripID
        self.day = day
        self.text = text
        self.photoAssetIDs = photoAssetIDs
        self.inlinePhotoDatas = inlinePhotoDatas
    }

    func toDTO() -> TripEntryDTO {
        TripEntryDTO(id: id, day: day, text: text, photoAssetIDs: photoAssetIDs)
    }
}

@Model
final class WeightEntryEntity {
    @Attribute(.unique) var id: UUID
    var dogID: UUID
    var date: Date
    var kg: Double
    var note: String?

    init(id: UUID = UUID(), dogID: UUID, date: Date = .now, kg: Double, note: String? = nil) {
        self.id = id
        self.dogID = dogID
        self.date = date
        self.kg = kg
        self.note = note
    }

    func toDTO() -> WeightEntryDTO {
        WeightEntryDTO(id: id, dogID: dogID, date: date, kg: kg, note: note)
    }
}

@Model
final class SocialItemEntity {
    @Attribute(.unique) var id: UUID
    var category: String
    var title: String
    var builtin: Bool
    var sortOrder: Int

    init(id: UUID = UUID(), category: String, title: String, builtin: Bool = true, sortOrder: Int = 0) {
        self.id = id
        self.category = category
        self.title = title
        self.builtin = builtin
        self.sortOrder = sortOrder
    }

    func toDTO() -> SocialItemDTO {
        SocialItemDTO(id: id, category: category, title: title, builtin: builtin)
    }
}

@Model
final class SocialExposureEntity {
    @Attribute(.unique) var id: UUID
    var dogID: UUID
    var itemID: UUID
    var date: Date
    var reactionRaw: String
    var walkID: UUID?
    var note: String?

    init(
        id: UUID = UUID(),
        dogID: UUID,
        itemID: UUID,
        date: Date = .now,
        reaction: SocialReaction,
        walkID: UUID? = nil,
        note: String? = nil
    ) {
        self.id = id
        self.dogID = dogID
        self.itemID = itemID
        self.date = date
        self.reactionRaw = reaction.rawValue
        self.walkID = walkID
        self.note = note
    }

    var reaction: SocialReaction {
        get { SocialReaction(rawValue: reactionRaw) ?? .calm }
        set { reactionRaw = newValue.rawValue }
    }

    func toDTO() -> SocialExposureDTO {
        SocialExposureDTO(
            id: id,
            dogID: dogID,
            itemID: itemID,
            date: date,
            reaction: reaction,
            walkID: walkID,
            note: note
        )
    }
}

enum DogWalkModelContainer {
    static let schema = Schema([
        DogEntity.self,
        WalkerEntity.self,
        WalkEntity.self,
        WalkEventEntity.self,
        TripEntity.self,
        TripEntryEntity.self,
        WeightEntryEntity.self,
        SocialItemEntity.self,
        SocialExposureEntity.self
    ])

    @MainActor
    static func makeShared() -> ModelContainer {
        // 优先使用 App Group 共享目录以供快捷指令/小组件无缝读取，签名未配置 App Group 时自动回落应用沙盒。
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: DogWalkSchema.appGroupID) {
            let storeURL = groupURL.appendingPathComponent("DogWalk.store")
            let config = ModelConfiguration(schema: schema, url: storeURL, cloudKitDatabase: .none)
            if let container = try? ModelContainer(for: schema, configurations: [config]) {
                return container
            }
        }
        let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [fallback])
        } catch {
            fatalError("无法初始化 SwiftData 本地数据库：\(error)")
        }
    }

    @MainActor
    static func seedInitialDataIfNeeded(context: ModelContext) {
        let walkerDescriptor = FetchDescriptor<WalkerEntity>()
        if ((try? context.fetchCount(walkerDescriptor)) ?? 0) == 0 {
            context.insert(WalkerEntity(name: "我", isMe: true))
        }

        let socialDescriptor = FetchDescriptor<SocialItemEntity>()
        if ((try? context.fetchCount(socialDescriptor)) ?? 0) == 0 {
            for (idx, item) in SocializationCatalog.builtinItems.enumerated() {
                context.insert(SocialItemEntity(
                    id: item.id,
                    category: item.category,
                    title: item.title,
                    builtin: true,
                    sortOrder: idx
                ))
            }
        }

        // 不预置任何个人狗狗档案：新用户首次启动由首页引导创建自己的狗狗。
        try? context.save()
    }
}
