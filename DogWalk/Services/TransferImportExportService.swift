import DogWalkCore
import Foundation
import SwiftData

struct ImportPreviewSummary: Identifiable {
    let id = UUID()
    let sourceFilename: String
    let envelope: DogWalkTransferEnvelope
    let newWalkCount: Int
    let duplicateWalkCount: Int
}

@MainActor
enum TransferImportExportService {
    /// 生成整库 `.dogwalk` 完整备份（用于卸载重装或换机恢复）。
    static func exportFullBackup(context: ModelContext) throws -> URL {
        let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
        let walkers = (try? context.fetch(FetchDescriptor<WalkerEntity>())) ?? []
        let walks = (try? context.fetch(FetchDescriptor<WalkEntity>(sortBy: [SortDescriptor(\.startDate, order: .reverse)]))) ?? []
        let events = (try? context.fetch(FetchDescriptor<WalkEventEntity>())) ?? []
        let trips = (try? context.fetch(FetchDescriptor<TripEntity>())) ?? []
        let tripEntries = (try? context.fetch(FetchDescriptor<TripEntryEntity>())) ?? []
        let weights = (try? context.fetch(FetchDescriptor<WeightEntryEntity>())) ?? []
        let socialItems = (try? context.fetch(FetchDescriptor<SocialItemEntity>())) ?? []
        let exposures = (try? context.fetch(FetchDescriptor<SocialExposureEntity>())) ?? []

        let eventsByWalk = Dictionary(grouping: events.compactMap { $0.walkID != nil ? $0.toDTO() : nil }, by: { $0.walkID! })
        let standaloneEvents = events.filter { $0.walkID == nil }.map { $0.toDTO() }
        let entriesByTrip = Dictionary(grouping: tripEntries, by: \.tripID)

        let envelope = DogWalkTransferEnvelope(
            dogs: dogs.map { $0.toDTO() },
            walkers: walkers.map { $0.toDTO() },
            walks: walks.map { $0.toDTO(events: eventsByWalk[$0.id] ?? []) },
            standaloneEvents: standaloneEvents,
            trips: trips.map { $0.toDTO(entries: (entriesByTrip[$0.id] ?? []).map { $0.toDTO() }) },
            weights: weights.map { $0.toDTO() },
            socialItems: socialItems.map { $0.toDTO() },
            socialExposures: exposures.map { $0.toDTO() }
        )

        let data = try DogWalkJSON.makeEncoder(prettyPrinted: true).encode(envelope)
        let day = ChineseFormat.dayKey(.now)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("带狗去备份-\(day).dogwalk")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    static func exportSingleWalkPackage(_ walk: WalkEntity, events: [WalkEventEntity], dogDTOs: [DogProfileDTO]) throws -> URL {
        let dto = walk.toDTO(events: events.map { $0.toDTO() })
        let envelope = DogWalkTransferEnvelope(dogs: dogDTOs, walks: [dto])
        let data = try DogWalkJSON.makeEncoder(prettyPrinted: true).encode(envelope)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("遛狗-\(ChineseFormat.dayKey(walk.startDate)).dogwalk")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    static func exportSingleWalkGPX(_ walk: WalkEntity, events: [WalkEventEntity]) throws -> URL {
        let dto = walk.toDTO(events: events.map { $0.toDTO() })
        let gpx = GPXCodec.exportGPX(for: dto)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("遛狗-\(ChineseFormat.dayKey(walk.startDate)).gpx")
        try Data(gpx.utf8).write(to: outURL, options: .atomic)
        return outURL
    }

    static func parseImportFile(url: URL, context: ModelContext) throws -> ImportPreviewSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()

        let envelope: DogWalkTransferEnvelope
        if ext == "gpx" || ext == "xml" {
            let walk = try GPXCodec.parseGPX(data: data, defaultWalkerName: "代遛/外部导入")
            envelope = DogWalkTransferEnvelope(walks: [walk])
        } else {
            envelope = try DogWalkJSON.makeDecoder().decode(DogWalkTransferEnvelope.self, from: data)
        }

        let existingWalks = (try? context.fetch(FetchDescriptor<WalkEntity>())) ?? []
        let fingerprints = existingWalks.map {
            ExistingWalkFingerprint(id: $0.id, hkWorkoutID: $0.hkWorkoutID, startDate: $0.startDate, endDate: $0.endDate)
        }

        var newCount = 0
        var dupCount = 0
        for candidate in envelope.walks {
            if DeduplicationEngine.findDuplicate(for: candidate, against: fingerprints) != nil {
                dupCount += 1
            } else {
                newCount += 1
            }
        }

        return ImportPreviewSummary(
            sourceFilename: url.lastPathComponent,
            envelope: envelope,
            newWalkCount: newCount,
            duplicateWalkCount: dupCount
        )
    }

    /// 正式导入（自动跳过重复遛狗，支持覆盖指定狗和遛狗人）。
    @discardableResult
    static func commitImport(
        envelope: DogWalkTransferEnvelope,
        overrideDogIDs: [UUID]?,
        overrideWalker: WalkerEntity?,
        context: ModelContext
    ) -> Int {
        // 合并缺失的狗狗与遛狗人
        let existingDogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
        let existingDogIDs = Set(existingDogs.map(\.id))
        for dog in envelope.dogs where !existingDogIDs.contains(dog.id) {
            context.insert(DogEntity(
                id: dog.id,
                name: dog.name,
                breed: dog.breed,
                birthday: dog.birthday,
                energyLevel: dog.energyLevel,
                customDailyGoalMinutes: dog.customDailyGoalMinutes,
                customPuppyCapMinutes: dog.customPuppyCapMinutes
            ))
        }

        let existingWalkers = (try? context.fetch(FetchDescriptor<WalkerEntity>())) ?? []
        let existingWalkerIDs = Set(existingWalkers.map(\.id))
        for walker in envelope.walkers where !existingWalkerIDs.contains(walker.id) {
            context.insert(WalkerEntity(id: walker.id, name: walker.name, isMe: false))
        }

        let existingWalks = (try? context.fetch(FetchDescriptor<WalkEntity>())) ?? []
        var fingerprints = existingWalks.map {
            ExistingWalkFingerprint(id: $0.id, hkWorkoutID: $0.hkWorkoutID, startDate: $0.startDate, endDate: $0.endDate)
        }

        var importedCount = 0
        for walk in envelope.walks {
            if DeduplicationEngine.findDuplicate(for: walk, against: fingerprints) != nil {
                continue
            }
            let dogIDs = (overrideDogIDs?.isEmpty == false ? overrideDogIDs! : walk.dogIDs)
            let walkerID = overrideWalker?.id ?? walk.walkerID
            let walkerName = overrideWalker?.name ?? walk.walkerName

            let entity = WalkEntity(
                id: walk.id,
                startDate: walk.startDate,
                endDate: walk.endDate,
                activeSeconds: walk.activeSeconds,
                distanceMeters: walk.distanceMeters,
                averageHeartRate: walk.averageHeartRate,
                source: walk.source == .watch ? .watch : .importFile,
                walkerID: walkerID,
                walkerName: walkerName,
                hkWorkoutID: walk.hkWorkoutID,
                dogIDs: dogIDs,
                placeName: walk.placeName,
                cityName: walk.cityName,
                note: walk.note,
                points: walk.points,
                updatedAt: walk.updatedAt
            )
            context.insert(entity)

            for ev in walk.events {
                context.insert(WalkEventEntity(
                    id: ev.id,
                    walkID: walk.id,
                    type: ev.type,
                    timestamp: ev.timestamp,
                    latitude: ev.latitude,
                    longitude: ev.longitude,
                    stoolScore: ev.stoolScore,
                    dogID: ev.dogID ?? dogIDs.first,
                    socialItemID: ev.socialItemID,
                    reaction: ev.reaction,
                    note: ev.note
                ))
            }

            fingerprints.append(ExistingWalkFingerprint(
                id: walk.id,
                hkWorkoutID: walk.hkWorkoutID,
                startDate: walk.startDate,
                endDate: walk.endDate
            ))
            importedCount += 1
        }

        // 独立事件 / 体重 / 旅行 / 社会化去重导入
        let existingEventIDs = Set(((try? context.fetch(FetchDescriptor<WalkEventEntity>())) ?? []).map(\.id))
        for ev in envelope.standaloneEvents where !existingEventIDs.contains(ev.id) {
            context.insert(WalkEventEntity(
                id: ev.id,
                walkID: nil,
                type: ev.type,
                timestamp: ev.timestamp,
                latitude: ev.latitude,
                longitude: ev.longitude,
                stoolScore: ev.stoolScore,
                dogID: ev.dogID ?? overrideDogIDs?.first,
                socialItemID: ev.socialItemID,
                reaction: ev.reaction,
                note: ev.note
            ))
        }

        let existingWeightIDs = Set(((try? context.fetch(FetchDescriptor<WeightEntryEntity>())) ?? []).map(\.id))
        for w in envelope.weights where !existingWeightIDs.contains(w.id) {
            context.insert(WeightEntryEntity(id: w.id, dogID: w.dogID, date: w.date, kg: w.kg, note: w.note))
        }

        let existingTripIDs = Set(((try? context.fetch(FetchDescriptor<TripEntity>())) ?? []).map(\.id))
        for t in envelope.trips where !existingTripIDs.contains(t.id) {
            context.insert(TripEntity(
                id: t.id,
                title: t.title,
                startDate: t.startDate,
                endDate: t.endDate,
                city: t.city,
                coverAssetID: t.coverAssetID,
                note: t.note,
                walkIDs: t.walkIDs,
                updatedAt: t.updatedAt
            ))
            for entry in t.entries {
                context.insert(TripEntryEntity(id: entry.id, tripID: t.id, day: entry.day, text: entry.text, photoAssetIDs: entry.photoAssetIDs))
            }
        }

        let existingExpIDs = Set(((try? context.fetch(FetchDescriptor<SocialExposureEntity>())) ?? []).map(\.id))
        for exp in envelope.socialExposures where !existingExpIDs.contains(exp.id) {
            context.insert(SocialExposureEntity(
                id: exp.id,
                dogID: exp.dogID,
                itemID: exp.itemID,
                date: exp.date,
                reaction: exp.reaction,
                walkID: exp.walkID,
                note: exp.note
            ))
        }

        try? context.save()
        return importedCount
    }
}
