import DogWalkCore
import MapKit
import PhotosUI
import SwiftData
import SwiftUI

struct TripDetailView: View {
    @Bindable var trip: TripEntity

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \WalkEntity.startDate) private var allWalks: [WalkEntity]
    @Query(sort: \TripEntryEntity.day) private var allEntries: [TripEntryEntity]

    @State private var showAddEntrySheet = false
    @State private var showDeleteConfirm = false
    @State private var camera: MapCameraPosition = .automatic

    private var linkedWalks: [WalkEntity] {
        allWalks.filter { trip.walkIDs.contains($0.id) || $0.tripID == trip.id }
    }

    private var entries: [TripEntryEntity] {
        allEntries.filter { $0.tripID == trip.id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                tripRouteMap
                summaryCard
                walksInTripCard
                diaryTimelineSection
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showAddEntrySheet = true
                    } label: {
                        Label("写一篇日记", systemImage: "square.and.pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除旅行", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(isPresented: $showAddEntrySheet) {
            AddTripEntrySheet(trip: trip)
        }
        .confirmationDialog("删除这篇旅行日记？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除旅行（保留遛狗记录）", role: .destructive) {
                for w in linkedWalks { w.tripID = nil }
                for e in entries { context.delete(e) }
                context.delete(trip)
                try? context.save()
                session.afterDataChanged(context: context)
                dismiss()
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var tripRouteMap: some View {
        let allCoords = linkedWalks.flatMap { $0.routePoints }.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return ZStack {
            Map(position: $camera) {
                ForEach(linkedWalks) { walk in
                    let coords = walk.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                    if coords.count > 1 {
                        MapPolyline(coordinates: coords)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
                    }
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            if allCoords.isEmpty {
                Text("本次旅行暂无关联轨迹")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(ChineseFormat.fullDate(trip.startDate)) – \(ChineseFormat.shortMonthDay(trip.endDate))")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if let city = trip.city, !city.isEmpty {
                    Text(city)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            if let note = trip.note, !note.isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            let totalSec = linkedWalks.reduce(0) { $0 + $1.activeSeconds }
            let totalDist = linkedWalks.reduce(0.0) { $0 + $1.distanceMeters }
            HStack(spacing: 16) {
                Label("\(linkedWalks.count) 次散步", systemImage: "figure.walk")
                Label(ChineseFormat.duration(TimeInterval(totalSec)), systemImage: "clock")
                Label(ChineseFormat.distance(totalDist), systemImage: "map")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var walksInTripCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("关联的遛狗轨迹（\(linkedWalks.count)）")
                .font(.headline)
            if linkedWalks.isEmpty {
                Text("在遛狗详情页的「编辑」里可以把任意一次遛狗归入本次旅行。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(linkedWalks) { walk in
                    NavigationLink {
                        WalkDetailView(walk: walk)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(walk.placeName ?? "户外散步")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(ChineseFormat.dateTime(walk.startDate))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(ChineseFormat.duration(TimeInterval(walk.activeSeconds))) · \(ChineseFormat.distance(walk.distanceMeters))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private var diaryTimelineSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("每日旅行日记（\(entries.count)）")
                    .font(.headline)
                Spacer()
                Button {
                    showAddEntrySheet = true
                } label: {
                    Label("写一条", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.medium))
                }
            }

            if entries.isEmpty {
                VStack(spacing: 8) {
                    Text("用几张照片和两句话记录狗狗这一天的发现。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(ChineseFormat.fullDate(entry.day))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            Button(role: .destructive) {
                                context.delete(entry)
                                trip.updatedAt = .now
                                try? context.save()
                                session.afterDataChanged(context: context)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.caption)
                            }
                        }

                        if !entry.inlinePhotoDatas.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(entry.inlinePhotoDatas.enumerated()), id: \.offset) { _, data in
                                        if let img = UIImage(data: data) {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 148, height: 148)
                                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                        }
                                    }
                                }
                            }
                        }

                        if !entry.text.isEmpty {
                            Text(entry.text)
                                .font(.subheadline)
                        }
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                }
            }
        }
    }
}

struct AddTripEntrySheet: View {
    let trip: TripEntity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @State private var day = Date()
    @State private var text = ""
    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var previewDatas: [Data] = []
    @State private var assetIDs: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("日期与文字") {
                    DatePicker("日期", selection: $day, displayedComponents: .date)
                    TextField("记下今天带狗去了哪里、遇到了什么趣事…", text: $text, axis: .vertical)
                        .lineLimit(3...8)
                }

                Section("照片（最多 6 张）") {
                    PhotosPicker(selection: $pickedItems, maxSelectionCount: 6, matching: .images) {
                        Label("从相册选择照片", systemImage: "photo.on.rectangle.angled")
                    }
                    if !previewDatas.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(previewDatas.enumerated()), id: \.offset) { _, data in
                                    if let img = UIImage(data: data) {
                                        Image(uiImage: img)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 96, height: 96)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("新增旅行日记")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                day = max(trip.startDate, min(trip.endDate, Date()))
            }
            .onChange(of: pickedItems) { _, items in
                Task {
                    var loaded: [Data] = []
                    var ids: [String] = []
                    for item in items {
                        if let id = item.itemIdentifier { ids.append(id) }
                        if let raw = try? await item.loadTransferable(type: Data.self),
                           let uiImg = UIImage(data: raw),
                           let compressed = uiImg.jpegData(compressionQuality: 0.7) {
                            loaded.append(compressed)
                        }
                    }
                    previewDatas = loaded
                    assetIDs = ids
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let entry = TripEntryEntity(
                            tripID: trip.id,
                            day: day,
                            text: text,
                            photoAssetIDs: assetIDs,
                            inlinePhotoDatas: previewDatas
                        )
                        context.insert(entry)
                        trip.updatedAt = .now
                        try? context.save()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && previewDatas.isEmpty)
                }
            }
        }
    }
}
