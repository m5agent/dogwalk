import HealthKit
import MapKit
import SwiftUI

struct WalkDetailView: View {
    let workout: HKWorkout

    @EnvironmentObject private var health: HealthKitService
    @EnvironmentObject private var store: WalkTagStore

    @State private var route: [CLLocationCoordinate2D] = []
    @State private var camera: MapCameraPosition = .automatic
    @State private var isLoadingRoute = true
    @State private var showRemoveConfirm = false

    private var tag: WalkTag? {
        store.tag(for: workout.uuid)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                mapView
                statsGrid

                if let tag {
                    tagSection(tag)
                }
            }
            .padding()
        }
        .navigationTitle("遛狗详情")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let coordinates = (try? await health.route(for: workout)) ?? []
            route = coordinates
            if coordinates.count > 1 {
                camera = .region(region(for: coordinates))
            }
            isLoadingRoute = false
        }
        .confirmationDialog("取消这次遛狗标记？", isPresented: $showRemoveConfirm, titleVisibility: .visible) {
            Button("取消标记", role: .destructive) {
                store.removeTag(workoutUUID: workout.uuid)
            }
            Button("返回", role: .cancel) {}
        } message: {
            Text("只删除本机的遛狗标签，健康 App 里的训练不会动。")
        }
    }

    private var mapView: some View {
        ZStack {
            Map(position: $camera) {
                if route.count > 1 {
                    MapPolyline(coordinates: route)
                        .stroke(
                            .blue,
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                        )
                }
            }
            .mapStyle(.standard(elevation: .realistic))

            if isLoadingRoute {
                ProgressView()
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            } else if route.isEmpty {
                Text("这次训练没有路线")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
            }
        }
        .frame(height: 280)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var statsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: 12
        ) {
            metric("时长", Format.duration(workout.duration), systemImage: "clock")
            metric("距离", distanceText, systemImage: "figure.walk")
            metric("活动热量", energyText, systemImage: "flame")
            metric("平均心率", heartRateText, systemImage: "heart")
        }
    }

    private func metric(_ title: String, _ value: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func tagSection(_ tag: WalkTag) -> some View {
        let names = store.dogs
            .filter { tag.dogIDs.contains($0.id) }
            .map(\.name)

        return VStack(alignment: .leading, spacing: 10) {
            Text("遛狗标签")
                .font(.headline)

            Text(names.isEmpty ? "未指定狗" : names.joined(separator: "、"))
                .foregroundStyle(.secondary)

            if let note = tag.note, !note.isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button("取消遛狗标记", role: .destructive) {
                showRemoveConfirm = true
            }
            .font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var distanceText: String {
        guard let distance = health.distanceMeters(for: workout) else { return "—" }
        return Format.distance(distance)
    }

    private var energyText: String {
        guard let energy = health.activeEnergyKilocalories(for: workout) else { return "—" }
        return Format.energy(energy)
    }

    private var heartRateText: String {
        guard let heartRate = health.averageHeartRate(for: workout) else { return "—" }
        return Format.heartRate(heartRate)
    }

    private func region(for coordinates: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let latitudes = coordinates.map(\.latitude)
        let longitudes = coordinates.map(\.longitude)

        let minLatitude = latitudes.min() ?? 0
        let maxLatitude = latitudes.max() ?? 0
        let minLongitude = longitudes.min() ?? 0
        let maxLongitude = longitudes.max() ?? 0

        let center = CLLocationCoordinate2D(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLatitude - minLatitude) * 1.4, 0.002),
            longitudeDelta: max((maxLongitude - minLongitude) * 1.4, 0.002)
        )
        return MKCoordinateRegion(center: center, span: span)
    }
}
