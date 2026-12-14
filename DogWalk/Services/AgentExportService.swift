import DogWalkCore
import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class AgentExportService {
    static let shared = AgentExportService()

    var pendingProposals: [AgentInboxProposal] = []
    var lastSyncError: String?
    var isSyncing = false

    func saveFolderSelection(url: URL, settings: AppSettingsStore) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        settings.agentFolderBookmark = bookmark
        settings.agentFolderName = url.lastPathComponent
        settings.agentSyncEnabled = true
        lastSyncError = nil
    }

    func resolveBookmark(settings: AppSettingsStore) -> URL? {
        guard let data = settings.agentFolderBookmark else { return nil }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale) else {
            return nil
        }
        if isStale, let refreshed = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            settings.agentFolderBookmark = refreshed
        }
        return url
    }

    /// 按 L0 开放格式原子增量写出完整 Agent 目录（含 llms.txt / manifest.json / index.json / walks / stats / inbox）。
    func syncNow(context: ModelContext, settings: AppSettingsStore) {
        guard settings.agentSyncEnabled else { return }
        guard let rootURL = resolveBookmark(settings: settings) else {
            lastSyncError = "尚未授权 Agent 同步文件夹，请重新选择目录。"
            return
        }

        isSyncing = true
        defer { isSyncing = false }

        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }

        do {
            let fm = FileManager.default
            let encoder = DogWalkJSON.makeEncoder(prettyPrinted: true)
            let privacy = settings.effectiveAgentPrivacy

            try fm.createDirectory(at: rootURL.appendingPathComponent("walks"), withIntermediateDirectories: true)
            try fm.createDirectory(at: rootURL.appendingPathComponent("trips"), withIntermediateDirectories: true)
            try fm.createDirectory(at: rootURL.appendingPathComponent("stats"), withIntermediateDirectories: true)
            try fm.createDirectory(at: rootURL.appendingPathComponent("inbox"), withIntermediateDirectories: true)

            let dogs = (try? context.fetch(FetchDescriptor<DogEntity>())) ?? []
            let walks = (try? context.fetch(FetchDescriptor<WalkEntity>(sortBy: [SortDescriptor(\.startDate, order: .reverse)]))) ?? []
            let allEvents = (try? context.fetch(FetchDescriptor<WalkEventEntity>())) ?? []
            let trips = (try? context.fetch(FetchDescriptor<TripEntity>())) ?? []
            let tripEntries = (try? context.fetch(FetchDescriptor<TripEntryEntity>())) ?? []
            let weights = (try? context.fetch(FetchDescriptor<WeightEntryEntity>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
            let socialItems = (try? context.fetch(FetchDescriptor<SocialItemEntity>())) ?? []
            let socialExposures = (try? context.fetch(FetchDescriptor<SocialExposureEntity>())) ?? []

            let dogDTOs = dogs.map { $0.toDTO() }
            let dogNamesByID = Dictionary(uniqueKeysWithValues: dogDTOs.map { ($0.id, $0.name) })
            let socialTitlesByID = Dictionary(uniqueKeysWithValues: socialItems.map { ($0.id, $0.title) })
            let eventsByWalkID = Dictionary(grouping: allEvents.compactMap { $0.walkID != nil ? $0.toDTO() : nil }, by: { $0.walkID! })

            var indexEntries: [AgentIndexEntry] = []
            var redactedWalkDTOs: [WalkRecordDTO] = []

            let ymFormatter = DateFormatter()
            ymFormatter.locale = Locale(identifier: "en_US_POSIX")
            ymFormatter.dateFormat = "yyyy/MM"

            for walk in walks {
                let rawDTO = walk.toDTO(events: eventsByWalkID[walk.id] ?? [])
                let redacted = PrivacyRedactor.redact(walk: rawDTO, settings: privacy)
                redactedWalkDTOs.append(redacted)

                let ym = ymFormatter.string(from: walk.startDate)
                let dir = rootURL.appendingPathComponent("walks/\(ym)", isDirectory: true)
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)

                let base = walk.id.uuidString
                let jsonRel = "walks/\(ym)/\(base).json"
                let mdRel = "walks/\(ym)/\(base).md"
                var gpxRel: String? = nil

                try encoder.encode(redacted).write(to: rootURL.appendingPathComponent(jsonRel), options: .atomic)
                let md = PrivacyRedactor.renderWalkMarkdown(
                    walk: redacted,
                    dogNamesByID: dogNamesByID,
                    socialTitlesByID: socialTitlesByID
                )
                try Data(md.utf8).write(to: rootURL.appendingPathComponent(mdRel), options: .atomic)

                if privacy.includeRoutes, privacy.mode != .placeNameOnly, !redacted.points.isEmpty {
                    let rel = "walks/\(ym)/\(base).gpx"
                    let gpx = GPXCodec.exportGPX(for: redacted)
                    try Data(gpx.utf8).write(to: rootURL.appendingPathComponent(rel), options: .atomic)
                    gpxRel = rel
                }

                indexEntries.append(AgentIndexEntry(
                    walkID: walk.id,
                    startDate: walk.startDate,
                    activeSeconds: walk.activeSeconds,
                    distanceMeters: walk.distanceMeters,
                    placeName: walk.placeName,
                    cityName: walk.cityName,
                    walkerName: walk.walkerName,
                    dogIDs: walk.dogIDs,
                    jsonPath: jsonRel,
                    markdownPath: mdRel,
                    gpxPath: gpxRel,
                    updatedAt: walk.updatedAt
                ))
            }

            try encoder.encode(dogDTOs).write(to: rootURL.appendingPathComponent("dogs.json"), options: .atomic)

            let places = PlaceClusterEngine.cluster(walks: redactedWalkDTOs)
            try encoder.encode(places).write(to: rootURL.appendingPathComponent("places.json"), options: .atomic)

            // 按天聚合统计（包含在家/阳台独立记录的排泄事件）
            let dailyStats = buildDailyStats(walks: redactedWalkDTOs, allEvents: allEvents.map { $0.toDTO() }, includePotty: privacy.includePottyEvents)
            try encoder.encode(dailyStats).write(to: rootURL.appendingPathComponent("stats/daily.json"), options: .atomic)

            if privacy.includeTrips {
                let entriesByTrip = Dictionary(grouping: tripEntries, by: \.tripID)
                for trip in trips {
                    let dto = trip.toDTO(entries: (entriesByTrip[trip.id] ?? []).map { $0.toDTO() })
                    try encoder.encode(dto).write(to: rootURL.appendingPathComponent("trips/\(trip.id.uuidString).json"), options: .atomic)
                }
            }

            if privacy.includeWeights {
                try encoder.encode(weights.map { $0.toDTO() }).write(to: rootURL.appendingPathComponent("weights.json"), options: .atomic)
            }

            if privacy.includeSocialization {
                struct SocialPayload: Codable {
                    let items: [SocialItemDTO]
                    let exposures: [SocialExposureDTO]
                }
                let payload = SocialPayload(items: socialItems.map { $0.toDTO() }, exposures: socialExposures.map { $0.toDTO() })
                try encoder.encode(payload).write(to: rootURL.appendingPathComponent("socialization.json"), options: .atomic)
            }

            let index = AgentIndex(walks: indexEntries)
            try encoder.encode(index).write(to: rootURL.appendingPathComponent("index.json"), options: .atomic)

            var categories: [String] = ["walks", "dogs", "places", "daily_stats"]
            if privacy.includeRoutes && privacy.mode != .placeNameOnly { categories.append("routes_gpx") }
            if privacy.includePottyEvents { categories.append("potty_events") }
            if privacy.includeWeights { categories.append("weights") }
            if privacy.includeSocialization { categories.append("socialization") }
            if privacy.includeTrips { categories.append("trips") }

            let manifest = AgentManifest(
                privacyMode: privacy.mode,
                homeRedactionRadiusMeters: privacy.mode == .homeRadius ? privacy.homeRadiusMeters : nil,
                includedCategories: categories,
                walkCount: walks.count,
                dogCount: dogs.count
            )
            try encoder.encode(manifest).write(to: rootURL.appendingPathComponent("manifest.json"), options: .atomic)
            try encoder.encode(settings.uiLayout.sanitized()).write(to: rootURL.appendingPathComponent("ui_layout.json"), options: .atomic)
            try Data(PrivacyRedactor.renderLLMsGuide().utf8).write(to: rootURL.appendingPathComponent("llms.txt"), options: .atomic)

            settings.agentLastSyncDate = .now
            lastSyncError = nil
            refreshInbox(settings: settings)
        } catch {
            lastSyncError = "Agent 目录写出失败：\(error.localizedDescription)"
        }
    }

    func refreshInbox(settings: AppSettingsStore) {
        guard settings.agentSyncEnabled, let rootURL = resolveBookmark(settings: settings) else {
            pendingProposals = []
            return
        }
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }
        let inboxURL = rootURL.appendingPathComponent("inbox", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil) else {
            pendingProposals = []
            return
        }
        let decoder = DogWalkJSON.makeDecoder()
        pendingProposals = files
            .filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return try? decoder.decode(AgentInboxProposal.self, from: data)
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    func acceptProposal(_ proposal: AgentInboxProposal, context: ModelContext, settings: AppSettingsStore) {
        switch proposal.kind {
        case .walkEvent:
            let ev = WalkEventEntity(
                walkID: proposal.walkID,
                type: proposal.eventType ?? .note,
                timestamp: proposal.timestamp,
                stoolScore: proposal.stoolScore,
                dogID: proposal.dogID ?? settings.selectedDogID,
                note: proposal.text
            )
            context.insert(ev)
        case .weight:
            if let kg = proposal.weightKg, kg > 0,
               let dogID = proposal.dogID ?? settings.selectedDogID {
                context.insert(WeightEntryEntity(dogID: dogID, date: proposal.timestamp, kg: kg, note: proposal.text))
            }
        case .tripNote:
            if let tripID = proposal.tripID, let text = proposal.text, !text.isEmpty {
                context.insert(TripEntryEntity(tripID: tripID, day: proposal.timestamp, text: text))
            }
        case .walkNote:
            if let walkID = proposal.walkID, let text = proposal.text, !text.isEmpty {
                let descriptor = FetchDescriptor<WalkEntity>(predicate: #Predicate { $0.id == walkID })
                if let walk = try? context.fetch(descriptor).first {
                    walk.note = [walk.note, text].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: "\n")
                    walk.updatedAt = .now
                }
            }
        case .uiLayout:
            if let proposedLayout = proposal.uiLayout {
                settings.uiLayout = proposedLayout.sanitized()
                WalkSessionManager.shared.syncDogsCatalogToWatch()
            }
        }
        try? context.save()
        removeProposalFile(id: proposal.id, settings: settings)
        syncNow(context: context, settings: settings)
    }

    func rejectProposal(_ proposal: AgentInboxProposal, settings: AppSettingsStore) {
        removeProposalFile(id: proposal.id, settings: settings)
        refreshInbox(settings: settings)
    }

    private func removeProposalFile(id: UUID, settings: AppSettingsStore) {
        guard let rootURL = resolveBookmark(settings: settings) else { return }
        let accessed = rootURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { rootURL.stopAccessingSecurityScopedResource() }
        }
        let inboxURL = rootURL.appendingPathComponent("inbox", isDirectory: true)
        if let files = try? FileManager.default.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil) {
            let decoder = DogWalkJSON.makeDecoder()
            for file in files where file.pathExtension.lowercased() == "json" {
                if let data = try? Data(contentsOf: file),
                   let decoded = try? decoder.decode(AgentInboxProposal.self, from: data),
                   decoded.id == id {
                    try? FileManager.default.removeItem(at: file)
                }
            }
        }
    }

    private func buildDailyStats(walks: [WalkRecordDTO], allEvents: [WalkEventDTO], includePotty: Bool) -> [AgentDailyStat] {
        var map: [String: AgentDailyStat] = [:]
        for walk in walks {
            let key = ChineseFormat.dayKey(walk.startDate)
            var stat = map[key] ?? AgentDailyStat(dayKey: key, walkCount: 0, totalActiveSeconds: 0, totalDistanceMeters: 0, peeCount: 0, poopCount: 0)
            stat.walkCount += 1
            stat.totalActiveSeconds += walk.activeSeconds
            stat.totalDistanceMeters += walk.distanceMeters
            map[key] = stat
        }
        if includePotty {
            for ev in allEvents where ev.type == .pee || ev.type == .poop {
                let key = ChineseFormat.dayKey(ev.timestamp)
                var stat = map[key] ?? AgentDailyStat(dayKey: key, walkCount: 0, totalActiveSeconds: 0, totalDistanceMeters: 0, peeCount: 0, poopCount: 0)
                if ev.type == .pee { stat.peeCount += 1 }
                if ev.type == .poop { stat.poopCount += 1 }
                map[key] = stat
            }
        }
        return map.values.sorted { $0.dayKey > $1.dayKey }
    }
}
