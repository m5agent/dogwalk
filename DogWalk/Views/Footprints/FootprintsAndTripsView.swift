import DogWalkCore
import MapKit
import SwiftData
import SwiftUI

struct FootprintsAndTripsView: View {
    enum Mode: String, CaseIterable {
        case footprints = "足迹地图"
        case trips = "旅行日记"
    }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \WalkEntity.startDate, order: .reverse) private var walks: [WalkEntity]
    @Query(sort: \TripEntity.startDate, order: .reverse) private var trips: [TripEntity]

    @State private var mode: Mode = .footprints
    @State private var camera: MapCameraPosition = .automatic
    @State private var selectedPlaceID: String?
    @State private var showCreateTripSheet = false

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    private var walkDTOs: [WalkRecordDTO] {
        walks.map { $0.toDTO() }
    }

    private var clusters: [PlaceCluster] {
        PlaceClusterEngine.cluster(walks: walkDTOs)
    }

    private var tripSuggestions: [TripSuggestion] {
        PlaceClusterEngine.detectTripSuggestions(
            walks: walkDTOs,
            existingTrips: trips.map { $0.toDTO() },
            homeCenter: settings.homeCoordinate,
            thresholdKm: settings.tripDistanceThresholdKm
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("模式", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(palette.canvas)

                if mode == .footprints {
                    footprintsContent
                } else {
                    tripsContent
                }
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("足迹与旅行")
            .toolbar {
                if mode == .trips {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showCreateTripSheet = true
                        } label: {
                            Label("新建旅行", systemImage: "plus")
                        }
                    }
                }
            }
            .sheet(isPresented: $showCreateTripSheet) {
                CreateTripSheet(allWalks: walks)
            }
        }
    }

    // MARK: - 足迹地图模式

    private var footprintsContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                // 全轨迹叠加总地图
                Map(position: $camera) {
                    ForEach(walks) { walk in
                        let coords = walk.routePoints.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
                        if coords.count > 1 {
                            MapPolyline(coordinates: coords)
                                .stroke(Color.accentColor.opacity(0.85), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                        }
                    }
                    ForEach(clusters) { place in
                        Annotation(place.title, coordinate: CLLocationCoordinate2D(latitude: place.centroid.latitude, longitude: place.centroid.longitude)) {
                            Button {
                                selectedPlaceID = place.id
                                withAnimation {
                                    camera = .region(MKCoordinateRegion(
                                        center: CLLocationCoordinate2D(latitude: place.centroid.latitude, longitude: place.centroid.longitude),
                                        span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                                    ))
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(place.visitCount)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .frame(width: 24, height: 24)
                                        .background(selectedPlaceID == place.id ? Color.orange : Color.accentColor, in: Circle())
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .mapStyle(.standard(elevation: .realistic))
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 18))

                // 总览数字
                HStack(spacing: 10) {
                    footprintMetric(title: "去过地点", value: "\(clusters.count) 处", icon: "mappin.and.ellipse")
                    let cities = Set(walks.compactMap { $0.cityName?.isEmpty == false ? $0.cityName : nil })
                    footprintMetric(title: "解锁城市", value: "\(cities.count) 座", icon: "building.2")
                    let totalKm = walks.reduce(0.0) { $0 + $1.distanceMeters }
                    footprintMetric(title: "累计里程", value: ChineseFormat.distance(totalKm), icon: "figure.walk")
                }

                // 地点聚类列表
                VStack(alignment: .leading, spacing: 10) {
                    Text("带狗狗去过的地方")
                        .font(.headline)
                        .padding(.top, 4)

                    if clusters.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "map")
                                .font(.title)
                                .foregroundStyle(.secondary)
                            Text("带狗出门记录几次轨迹后，这里会自动汇总去过的每个公园和城市。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                    } else {
                        ForEach(clusters) { place in
                            Button {
                                selectedPlaceID = place.id
                                withAnimation {
                                    camera = .region(MKCoordinateRegion(
                                        center: CLLocationCoordinate2D(latitude: place.centroid.latitude, longitude: place.centroid.longitude),
                                        span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
                                    ))
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "mappin.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(selectedPlaceID == place.id ? Color.orange : Color.accentColor)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(place.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text([place.city, "最近 \(ChineseFormat.shortMonthDay(place.lastVisited))", ChineseFormat.distance(place.totalDistanceMeters)]
                                            .compactMap { $0 }
                                            .joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("去过 \(place.visitCount) 次")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                }
                                .padding(14)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func footprintMetric(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .warmCard(palette, padding: 12)
    }

    // MARK: - 旅行日记模式

    private var tripsContent: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !tripSuggestions.isEmpty {
                    ForEach(tripSuggestions) { suggestion in
                        tripSuggestionCard(suggestion)
                    }
                }

                if trips.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "suitcase.rolling")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("还没有狗狗旅行日记")
                            .font(.subheadline.weight(.semibold))
                        Text("在「设置」里标记常住地后，带狗去离家超过 \(Int(settings.tripDistanceThresholdKm)) 公里的地方会自动建议创建旅行，也可以点右上角手动新建。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("新建一次旅行") {
                            showCreateTripSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                    .padding(.horizontal, 20)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
                } else {
                    ForEach(trips) { trip in
                        NavigationLink {
                            TripDetailView(trip: trip)
                        } label: {
                            TripSummaryCard(
                                trip: trip,
                                linkedWalks: walks.filter { trip.walkIDs.contains($0.id) || $0.tripID == trip.id }
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
    }

    private func tripSuggestionCard(_ suggestion: TripSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(.orange)
                Text("发现远途出行（离家约 \(Int(suggestion.distanceFromHomeKm.rounded())) 公里）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            Text("带狗狗去了「\(suggestion.suggestedTitle)」，包含 \(suggestion.matchingWalkIDs.count) 次遛狗轨迹，要整理成一篇旅行日记吗？")
                .font(.subheadline)
            Button("一键创建「\(suggestion.suggestedTitle)」") {
                let trip = TripEntity(
                    title: suggestion.suggestedTitle,
                    startDate: suggestion.startDate,
                    endDate: suggestion.endDate,
                    city: suggestion.city,
                    walkIDs: suggestion.matchingWalkIDs
                )
                context.insert(trip)
                for walk in walks where suggestion.matchingWalkIDs.contains(walk.id) {
                    walk.tripID = trip.id
                }
                try? context.save()
                session.afterDataChanged(context: context)
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.orange.opacity(0.3), lineWidth: 1))
    }
}

struct TripSummaryCard: View {
    let trip: TripEntity
    let linkedWalks: [WalkEntity]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(trip.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                if let city = trip.city, !city.isEmpty {
                    Text(city)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
            }
            Text("\(ChineseFormat.fullDate(trip.startDate)) – \(ChineseFormat.shortMonthDay(trip.endDate))")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 14) {
                Label("\(linkedWalks.count) 次遛狗", systemImage: "figure.walk")
                let totalDist = linkedWalks.reduce(0.0) { $0 + $1.distanceMeters }
                Label(ChineseFormat.distance(totalDist), systemImage: "map")
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(15)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct CreateTripSheet: View {
    let allWalks: [WalkEntity]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @State private var title = ""
    @State private var city = ""
    @State private var startDate = Date()
    @State private var endDate = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("旅行信息") {
                    TextField("标题（如：惠州海边周末）", text: $title)
                    TextField("目的地城市（如：惠州市）", text: $city)
                    DatePicker("开始日期", selection: $startDate, displayedComponents: .date)
                    DatePicker("结束日期", selection: $endDate, in: startDate..., displayedComponents: .date)
                }
                Section("简介（可选）") {
                    TextField("这次带狗出门的整体记录", text: $note, axis: .vertical)
                        .lineLimit(2...4)
                }
            }
            .navigationTitle("新建旅行日记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建") {
                        let startOfFirst = ChineseFormat.calendar.startOfDay(for: startDate)
                        let endOfLast = ChineseFormat.calendar.date(byAdding: .day, value: 1, to: ChineseFormat.calendar.startOfDay(for: endDate)) ?? endDate
                        let autoWalks = allWalks.filter { $0.startDate >= startOfFirst && $0.startDate < endOfLast }
                        let trip = TripEntity(
                            title: title.isEmpty ? "带狗旅行" : title,
                            startDate: startDate,
                            endDate: endDate,
                            city: city.isEmpty ? nil : city,
                            note: note.isEmpty ? nil : note,
                            walkIDs: autoWalks.map(\.id)
                        )
                        context.insert(trip)
                        for w in autoWalks { w.tripID = trip.id }
                        try? context.save()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
