import DogWalkCore
import Foundation
import SwiftData

struct ImportPreviewSummary: Identifiable {
    let id = UUID()
    let sourceFilename: String
    let envelope: DogWalkTransferEnvelope
    let newWalkCount: Int
    let duplicateWalkCount: Int

    var isFullBackup: Bool {
        envelope.isFullBackup == true ||
        envelope.settings != nil ||
        (!envelope.dogs.isEmpty && !envelope.walkers.isEmpty)
    }

    /// 仅当不是整库备份、且包含未归属狗狗的记录（如外部 GPX）时，提示默认指定狗狗。
    var needsDogAssignment: Bool {
        !isFullBackup && envelope.walks.contains { $0.dogIDs.isEmpty }
    }
}

@MainActor
enum TransferImportExportService {
    private static let maxImportFileBytes = 100 * 1024 * 1024

    /// 生成整库 `.dogwalk` 完整无损备份（含头像、压缩照片、自定义社会化项、旅行关联与应用设置）。
    static func exportFullBackup(context: ModelContext) throws -> URL {
        let dogs = try context.fetch(FetchDescriptor<DogEntity>())
        let walkers = try context.fetch(FetchDescriptor<WalkerEntity>())
        let walks = try context.fetch(FetchDescriptor<WalkEntity>())
            .sorted { $0.startDate > $1.startDate }
        let events = try context.fetch(FetchDescriptor<WalkEventEntity>())
        let trips = try context.fetch(FetchDescriptor<TripEntity>())
        let tripEntries = try context.fetch(FetchDescriptor<TripEntryEntity>())
        let weights = try context.fetch(FetchDescriptor<WeightEntryEntity>())
        let socialItems = try context.fetch(FetchDescriptor<SocialItemEntity>())
        let exposures = try context.fetch(FetchDescriptor<SocialExposureEntity>())

        let eventsByWalk = Dictionary(grouping: events.compactMap { $0.walkID != nil ? $0.toDTO() : nil }, by: { $0.walkID! })
        let standaloneEvents = events.filter { $0.walkID == nil }.map { $0.toDTO() }
        let entriesByTrip = Dictionary(grouping: tripEntries, by: \.tripID)

        let envelope = DogWalkTransferEnvelope(
            isFullBackup: true,
            dogs: dogs.map { $0.toDTO(includeMedia: true) },
            walkers: walkers.map { $0.toDTO() },
            walks: walks.map { $0.toDTO(events: eventsByWalk[$0.id] ?? [], includeMedia: true) },
            standaloneEvents: standaloneEvents,
            trips: trips.map { $0.toDTO(entries: (entriesByTrip[$0.id] ?? []).map { $0.toDTO(includeMedia: true) }) },
            weights: weights.map { $0.toDTO() },
            socialItems: socialItems.map { $0.toDTO() },
            socialExposures: exposures.map { $0.toDTO() },
            settings: AppSettingsStore.shared.exportBackupSettings()
        )

        let data = try DogWalkJSON.makeEncoder(prettyPrinted: false).encode(envelope)
        let day = ChineseFormat.dayKey(.now)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("带狗去完整备份-\(day).dogwalk")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    static func exportSingleWalkPackage(_ walk: WalkEntity, events: [WalkEventEntity], dogDTOs: [DogProfileDTO]) throws -> URL {
        let dto = walk.toDTO(events: events.map { $0.toDTO() }, includeMedia: true)
        let envelope = DogWalkTransferEnvelope(isFullBackup: false, dogs: dogDTOs, walks: [dto])
        let data = try DogWalkJSON.makeEncoder(prettyPrinted: true).encode(envelope)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("遛狗-\(ChineseFormat.dayKey(walk.startDate))-\(walk.id.uuidString.prefix(6)).dogwalk")
        try data.write(to: outURL, options: .atomic)
        return outURL
    }

    static func exportSingleWalkGPX(_ walk: WalkEntity, events: [WalkEventEntity]) throws -> URL {
        let dto = walk.toDTO(events: events.map { $0.toDTO() })
        let gpx = GPXCodec.exportGPX(for: dto)
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("遛狗-\(ChineseFormat.dayKey(walk.startDate))-\(walk.id.uuidString.prefix(6)).gpx")
        try Data(gpx.utf8).write(to: outURL, options: .atomic)
        return outURL
    }

    static func parseImportFile(url: URL, context: ModelContext) throws -> ImportPreviewSummary {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize), size > maxImportFileBytes {
            throw NSError(domain: "DogWalkImport", code: 2, userInfo: [NSLocalizedDescriptionKey: "导入文件超过 100 MB 大小上限。"])
        }
        let data = try Data(contentsOf: url)
        let ext = url.pathExtension.lowercased()

        let envelope: DogWalkTransferEnvelope
        if ext == "gpx" || ext == "xml" {
            let walk = try GPXCodec.parseGPX(data: data, defaultWalkerName: "代遛/外部导入")
            envelope = DogWalkTransferEnvelope(isFullBackup: false, walks: [walk])
        } else {
            envelope = try DogWalkJSON.makeDecoder().decode(DogWalkTransferEnvelope.self, from: data)
        }

        let existingWalks = (try? context.fetch(FetchDescriptor<WalkEntity>())) ?? []
        var fingerprints = existingWalks.map { walk in
            ExistingWalkFingerprint(
                id: walk.id,
                hkWorkoutID: walk.hkWorkoutID,
                startDate: walk.startDate,
                endDate: walk.endDate,
                dogIDs: walk.dogIDs,
                startCoordinate: walk.geoBounds?.center
            )
        }

        var newCount = 0
        var dupCount = 0
        for candidate in envelope.walks {
            if DeduplicationEngine.findDuplicate(for: candidate, against: fingerprints) != nil {
                dupCount += 1
            } else {
                newCount += 1
                // 同步加入已预览指纹，确保包内自重复时预览计数与提交计数 100% 一致
                fingerprints.append(ExistingWalkFingerprint(
                    id: candidate.id,
                    hkWorkoutID: candidate.hkWorkoutID,
                    startDate: candidate.startDate,
                    endDate: candidate.endDate,
                    dogIDs: candidate.dogIDs,
                    startCoordinate: candidate.points.first.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) } ?? candidate.bounds?.center
                ))
            }
        }

        return ImportPreviewSummary(
            sourceFilename: url.lastPathComponent,
            envelope: envelope,
            newWalkCount: newCount,
            duplicateWalkCount: dupCount
        )
    }

    @discardableResult
    static func commitImport(
        envelope: DogWalkTransferEnvelope,
        overrideDogIDs: [UUID]?,
        overrideWalker: WalkerEntity?,
        restoreSettings: Bool = false,
        forceImportTimeOverlaps: Bool = false,
        context: ModelContext
    ) throws -> Int {
        let importedIDs = try commitImportReturningWalkIDs(
            envelope: envelope,
            overrideDogIDs: overrideDogIDs,
            overrideWalker: overrideWalker,
            restoreSettings: restoreSettings,
            forceImportTimeOverlaps: forceImportTimeOverlaps,
            context: context
        )
        return importedIDs.count
    }

    /// 正式导入并返回本次新入库的 Walk UUID 列表（无损恢复自定义社会化项、照片/头像、来源、旅行关联与手表社会化进度）。
    @discardableResult
    static func commitImportReturningWalkIDs(
        envelope: DogWalkTransferEnvelope,
        overrideDogIDs: [UUID]?,
        overrideWalker: WalkerEntity?,
        restoreSettings: Bool = false,
        forceImportTimeOverlaps: Bool = false,
        context: ModelContext
    ) throws -> [UUID] {
        // 1. 恢复或合并狗狗档案（含压缩头像）
        let existingDogs = try context.fetch(FetchDescriptor<DogEntity>())
        let existingDogsByID = Dictionary(uniqueKeysWithValues: existingDogs.map { ($0.id, $0) })
        for dog in envelope.dogs {
            let decodedAvatar = dog.avatarDataBase64.flatMap { Data(base64Encoded: $0) }
            if let existing = existingDogsByID[dog.id] {
                if existing.avatarData == nil, let decodedAvatar {
                    existing.avatarData = decodedAvatar
                }
            } else {
                context.insert(DogEntity(
                    id: dog.id,
                    name: dog.name,
                    breed: dog.breed,
                    birthday: dog.birthday,
                    energyLevel: dog.energyLevel,
                    customDailyGoalMinutes: dog.customDailyGoalMinutes,
                    customPuppyCapMinutes: dog.customPuppyCapMinutes,
                    avatarData: decodedAvatar
                ))
            }
        }

        // 2. 合并遛狗人（避免重装恢复后产生两个“我”）
        let existingWalkers = try context.fetch(FetchDescriptor<WalkerEntity>())
        let existingWalkerIDs = Set(existingWalkers.map(\.id))
        let existingMe = existingWalkers.first(where: \.isMe)
        for walker in envelope.walkers where !existingWalkerIDs.contains(walker.id) {
            if walker.isMe, let existingMe, existingMe.name == walker.name {
                continue
            }
            context.insert(WalkerEntity(id: walker.id, name: walker.name, isMe: existingMe == nil && walker.isMe))
        }

        // 3. 恢复自定义社会化清单项（修复备份恢复丢失自定义项目的问题）
        let existingSocialItems = try context.fetch(FetchDescriptor<SocialItemEntity>())
        let existingSocialItemIDs = Set(existingSocialItems.map(\.id))
        var maxSortOrder = existingSocialItems.map(\.sortOrder).max() ?? 40
        for item in envelope.socialItems where !existingSocialItemIDs.contains(item.id) {
            maxSortOrder += 1
            context.insert(SocialItemEntity(
                id: item.id,
                category: item.category,
                title: item.title,
                builtin: item.builtin,
                sortOrder: maxSortOrder
            ))
        }

        // 4. 合并遛狗记录（保留原始 source、tripID、照片；同步写入事件与手表社会化进度）
        let existingWalks = try context.fetch(FetchDescriptor<WalkEntity>())
        var walksByID = Dictionary(uniqueKeysWithValues: existingWalks.map { ($0.id, $0) })
        var fingerprints = existingWalks.map { walk in
            ExistingWalkFingerprint(
                id: walk.id,
                hkWorkoutID: walk.hkWorkoutID,
                startDate: walk.startDate,
                endDate: walk.endDate,
                dogIDs: walk.dogIDs,
                startCoordinate: walk.geoBounds?.center
            )
        }
        var existingEventIDs = Set((try context.fetch(FetchDescriptor<WalkEventEntity>())).map(\.id))
        let existingExposures = try context.fetch(FetchDescriptor<SocialExposureEntity>())
        var existingExposureIDs = Set(existingExposures.map(\.id))
        // 用于防止同一 walk + item + timestamp 重复创建 SocialExposureEntity
        let envelopeExposureKeys: Set<String> = Set(envelope.socialExposures.map {
            "\($0.dogID.uuidString)|\($0.itemID.uuidString)|\(Int($0.date.timeIntervalSince1970))"
        })

        var importedWalkIDs: [UUID] = []
        for walk in envelope.walks {
            if let dup = DeduplicationEngine.findDuplicate(for: walk, against: fingerprints) {
                switch dup {
                case .exactID, .exactHealthKitID:
                    continue
                case .timeOverlap:
                    if !forceImportTimeOverlaps {
                        continue
                    }
                }
            }

            let dogIDs = (overrideDogIDs?.isEmpty == false ? overrideDogIDs! : walk.dogIDs)
            let walkerID = overrideWalker?.id ?? walk.walkerID
            let walkerName = overrideWalker?.name ?? walk.walkerName
            let decodedPhotos = (walk.inlinePhotosBase64 ?? []).compactMap { Data(base64Encoded: $0) }

            let entity = WalkEntity(
                id: walk.id,
                startDate: walk.startDate,
                endDate: walk.endDate,
                activeSeconds: walk.activeSeconds,
                distanceMeters: walk.distanceMeters,
                averageHeartRate: walk.averageHeartRate,
                source: walk.source,
                walkerID: walkerID,
                walkerName: walkerName,
                hkWorkoutID: walk.hkWorkoutID,
                dogIDs: dogIDs,
                tripID: walk.tripID,
                placeName: walk.placeName,
                cityName: walk.cityName,
                note: walk.note,
                photoAssetIDs: walk.photoAssetIDs ?? [],
                inlinePhotoDatas: decodedPhotos,
                points: walk.points,
                updatedAt: walk.updatedAt
            )
            context.insert(entity)
            walksByID[entity.id] = entity

            for ev in walk.events where !existingEventIDs.contains(ev.id) {
                existingEventIDs.insert(ev.id)
                let resolvedDogID = ev.dogID ?? dogIDs.first
                context.insert(WalkEventEntity(
                    id: ev.id,
                    walkID: walk.id,
                    type: ev.type,
                    timestamp: ev.timestamp,
                    latitude: ev.latitude,
                    longitude: ev.longitude,
                    stoolScore: ev.stoolScore,
                    dogID: resolvedDogID,
                    socialItemID: ev.socialItemID,
                    reaction: ev.reaction,
                    note: ev.note
                ))

                // 修复 P0-6：Apple Watch 回传的 .social 事件必须同步写入 SocialExposureEntity，否则不计入达标进度！
                if ev.type == .social, let itemID = ev.socialItemID, let targetDogID = resolvedDogID {
                    let dedupKey = "\(targetDogID.uuidString)|\(itemID.uuidString)|\(Int(ev.timestamp.timeIntervalSince1970))"
                    if !envelopeExposureKeys.contains(dedupKey) {
                        let exp = SocialExposureEntity(
                            dogID: targetDogID,
                            itemID: itemID,
                            date: ev.timestamp,
                            reaction: ev.reaction ?? .calm,
                            walkID: walk.id,
                            note: ev.note
                        )
                        existingExposureIDs.insert(exp.id)
                        context.insert(exp)
                    }
                }
            }

            fingerprints.append(ExistingWalkFingerprint(
                id: walk.id,
                hkWorkoutID: walk.hkWorkoutID,
                startDate: walk.startDate,
                endDate: walk.endDate,
                dogIDs: dogIDs,
                startCoordinate: walk.points.first.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) } ?? walk.bounds?.center
            ))
            importedWalkIDs.append(walk.id)
        }

        // 5. 独立事件 / 体重 / 旅行（含内联照片与 WalkEntity.tripID 回填）/ 社会化记录
        for ev in envelope.standaloneEvents where !existingEventIDs.contains(ev.id) {
            existingEventIDs.insert(ev.id)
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

        let existingWeightIDs = Set((try context.fetch(FetchDescriptor<WeightEntryEntity>())).map(\.id))
        for w in envelope.weights where !existingWeightIDs.contains(w.id) {
            context.insert(WeightEntryEntity(id: w.id, dogID: w.dogID, date: w.date, kg: w.kg, note: w.note))
        }

        let existingTripIDs = Set((try context.fetch(FetchDescriptor<TripEntity>())).map(\.id))
        let existingTripEntryIDs = Set((try context.fetch(FetchDescriptor<TripEntryEntity>())).map(\.id))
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
            for wid in t.walkIDs {
                if let walk = walksByID[wid], walk.tripID == nil {
                    walk.tripID = t.id
                }
            }
            for entry in t.entries where !existingTripEntryIDs.contains(entry.id) {
                let entryPhotos = (entry.inlinePhotosBase64 ?? []).compactMap { Data(base64Encoded: $0) }
                context.insert(TripEntryEntity(
                    id: entry.id,
                    tripID: t.id,
                    day: entry.day,
                    text: entry.text,
                    photoAssetIDs: entry.photoAssetIDs,
                    inlinePhotoDatas: entryPhotos
                ))
            }
        }

        for exp in envelope.socialExposures where !existingExposureIDs.contains(exp.id) {
            existingExposureIDs.insert(exp.id)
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

        try context.save()

        if restoreSettings, let backupSettings = envelope.settings {
            AppSettingsStore.shared.applyBackupSettings(backupSettings)
        }
        return importedWalkIDs
    }
}
