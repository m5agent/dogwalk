import DogWalkCore
import SwiftUI

/// 3:4 散步日记分享卡片（支持一键「隐藏真实位置 / 抽象轨迹」，防朋友圈与小红书泄露住址）。
struct WalkShareCardSheet: View {
    enum CardTheme: String, CaseIterable, Identifiable {
        case warmPaper = "暖阳手账"
        case oatLatte = "燕麦奶咖"
        case ultraDark = "星夜 Ultra"
        case photo = "狗狗照片"

        var id: String { rawValue }
    }

    let walk: WalkEntity
    let events: [WalkEventEntity]
    let dogs: [DogEntity]

    @Environment(\.dismiss) private var dismiss
    @State private var cardTheme: CardTheme = .warmPaper
    @State private var hideExactLocation = true
    @State private var renderedImage: UIImage?

    private var dogNames: String {
        let names = dogs.filter { walk.dogIDs.contains($0.id) }.map(\.name)
        return names.isEmpty ? "我的狗狗" : names.joined(separator: " & ")
    }

    private var coverPhotoData: Data? {
        walk.inlinePhotoDatas.first ?? dogs.first { walk.dogIDs.contains($0.id) }?.avatarData ?? dogs.first?.avatarData
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    shareCardCanvas
                        .frame(width: 315, height: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
                        .padding(.top, 8)

                    VStack(spacing: 12) {
                        Picker("卡片底版", selection: $cardTheme) {
                            ForEach(CardTheme.allCases) { t in
                                Text(t.rawValue).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)

                        Toggle(isOn: $hideExactLocation) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("隐藏真实地址与地标（防暴露住址）")
                                    .font(.subheadline.weight(.medium))
                                Text("开启后隐去小区/公园具体地名与起终点，仅展示抽象轨迹轮廓。")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(16)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                    if let renderedImage {
                        ShareLink(
                            item: Image(uiImage: renderedImage),
                            preview: SharePreview("带狗去 · \(dogNames) 的散步日记", image: Image(uiImage: renderedImage))
                        ) {
                            Label("保存或分享 3:4 打卡卡片", systemImage: "square.and.arrow.up")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("生成分享卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear { renderCardImage() }
            .onChange(of: cardTheme) { _, _ in renderCardImage() }
            .onChange(of: hideExactLocation) { _, _ in renderCardImage() }
        }
    }

    private var shareCardCanvas: some View {
        let isDark = (cardTheme == .ultraDark || cardTheme == .photo)
        let fg: Color = isDark ? .white : Color(hex: "#26211B")!
        let subFg: Color = isDark ? .white.opacity(0.75) : Color(hex: "#756B5E")!
        let accent: Color = {
            switch cardTheme {
            case .warmPaper: Color(hex: "#27855B")!
            case .oatLatte: Color(hex: "#8F6B50")!
            case .ultraDark: Color(hex: "#FF6B2B")!
            case .photo: Color(hex: "#FF9F5A")!
            }
        }()

        return ZStack {
            // 背景层
            switch cardTheme {
            case .warmPaper:
                LinearGradient(colors: [Color(hex: "#FBF7EF")!, Color(hex: "#F2E9DA")!], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .oatLatte:
                LinearGradient(colors: [Color(hex: "#FAF3EB")!, Color(hex: "#EFE2D4")!], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .ultraDark:
                LinearGradient(colors: [Color(hex: "#191E28")!, Color(hex: "#0D1016")!], startPoint: .topLeading, endPoint: .bottomTrailing)
            case .photo:
                if let data = coverPhotoData, let uiImg = UIImage(data: data) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFill()
                        .overlay(
                            LinearGradient(
                                colors: [.black.opacity(0.35), .black.opacity(0.18), .black.opacity(0.78)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                } else {
                    LinearGradient(colors: [Color(hex: "#205B45")!, Color(hex: "#11362A")!], startPoint: .top, endPoint: .bottom)
                }
            }

            VStack(alignment: .leading, spacing: 14) {
                // 顶部标题与日期
                HStack {
                    Label("带狗去", systemImage: "pawprint.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background((isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.85)), in: Capsule())
                    Spacer()
                    Text(ChineseFormat.fullDate(walk.startDate))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(subFg)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("带 \(dogNames) 去散步")
                        .font(.title2.bold())
                        .foregroundStyle(fg)
                    Text(hideExactLocation
                         ? "\(walk.cityName ?? "户外小径") · 已开启位置隐私"
                         : (walk.placeName ?? walk.cityName ?? "户外散步"))
                        .font(.caption)
                        .foregroundStyle(subFg)
                }

                // 中间抽象轨迹艺术画布（无底图门牌，纯净美观）
                AbstractRouteSilhouetteView(
                    points: walk.routePoints,
                    strokeColor: accent,
                    hideEndpoints: hideExactLocation
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(14)
                .background((isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.68)), in: RoundedRectangle(cornerRadius: 18))

                // 底部核心数据
                HStack(spacing: 0) {
                    cardStat(label: "时长", value: ChineseFormat.duration(TimeInterval(walk.activeSeconds)), fg: fg, sub: subFg)
                    Spacer()
                    cardStat(label: "距离", value: ChineseFormat.distance(walk.distanceMeters), fg: fg, sub: subFg)
                    Spacer()
                    let pee = events.filter { $0.type == .pee }.count
                    let poop = events.filter { $0.type == .poop }.count
                    cardStat(label: "排泄", value: "尿\(pee) · 便\(poop)", fg: fg, sub: subFg)
                }
                .padding(.horizontal, 4)

                if let note = walk.note, !note.isEmpty {
                    Text("“\(note)”")
                        .font(.caption)
                        .foregroundStyle(subFg)
                        .lineLimit(2)
                }
            }
            .padding(20)
        }
    }

    private func cardStat(label: String, value: String, fg: Color, sub: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(sub)
            Text(value).font(.subheadline.bold().monospacedDigit()).foregroundStyle(fg)
        }
    }

    @MainActor
    private func renderCardImage() {
        let renderer = ImageRenderer(
            content: shareCardCanvas
                .frame(width: 360, height: 480)
                .environment(\.locale, ChineseFormat.locale)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}

struct AbstractRouteSilhouetteView: View {
    let points: [RoutePoint]
    let strokeColor: Color
    let hideEndpoints: Bool

    var body: some View {
        GeometryReader { geo in
            if points.count >= 2 {
                let lats = points.map(\.latitude)
                let lons = points.map(\.longitude)
                let minLat = lats.min() ?? 0
                let maxLat = lats.max() ?? 0
                let minLon = lons.min() ?? 0
                let maxLon = lons.max() ?? 0
                let spanLat = max(maxLat - minLat, 0.0003)
                let spanLon = max(maxLon - minLon, 0.0003)
                let inset: CGFloat = 14
                let w = max(1, geo.size.width - inset * 2)
                let h = max(1, geo.size.height - inset * 2)
                let scale = min(w / spanLon, h / spanLat)
                let xPad = (geo.size.width - spanLon * scale) / 2
                let yPad = (geo.size.height - spanLat * scale) / 2

                let cgPoints: [CGPoint] = points.map { p in
                    CGPoint(
                        x: xPad + (p.longitude - minLon) * scale,
                        y: yPad + (maxLat - p.latitude) * scale
                    )
                }

                // 若开启隐藏位置，则轻度裁去起终点前/后 6% 的轨迹点，只保留抽象图形
                let displayPoints: [CGPoint] = {
                    guard hideEndpoints, cgPoints.count > 10 else { return cgPoints }
                    let trim = max(1, Int(Double(cgPoints.count) * 0.06))
                    return Array(cgPoints[trim..<(cgPoints.count - trim)])
                }()

                Path { path in
                    guard let first = displayPoints.first else { return }
                    path.move(to: first)
                    for pt in displayPoints.dropFirst() {
                        path.addLine(to: pt)
                    }
                }
                .stroke(strokeColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "pawprint.fill")
                        .font(.largeTitle)
                        .foregroundStyle(strokeColor.opacity(0.45))
                    Text("轻松散步时光")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
