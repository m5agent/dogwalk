import Charts
import DogWalkCore
import SwiftData
import SwiftUI

/// 看兽医前一键导出近 14 天肠胃排泄、性状与体重一页摘要图（纯本机渲染）。
struct VetSummarySheet: View {
    let dog: DogEntity

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \WalkEntity.startDate, order: .reverse) private var walks: [WalkEntity]
    @Query(sort: \WalkEventEntity.timestamp, order: .reverse) private var allEvents: [WalkEventEntity]
    @Query(sort: \WeightEntryEntity.date) private var allWeights: [WeightEntryEntity]

    @State private var renderedImage: UIImage?

    private var cutoff14Days: Date {
        ChineseFormat.calendar.date(byAdding: .day, value: -13, to: ChineseFormat.calendar.startOfDay(for: .now)) ?? .distantPast
    }

    private var recentWalks: [WalkEntity] {
        walks.filter { ($0.dogIDs.contains(dog.id) || $0.dogIDs.isEmpty) && $0.startDate >= cutoff14Days }
    }

    private var recentPoops: [WalkEventEntity] {
        allEvents.filter { $0.type == .poop && ($0.dogID == dog.id || $0.dogID == nil) && $0.timestamp >= cutoff14Days }
    }

    private var recentPees: [WalkEventEntity] {
        allEvents.filter { $0.type == .pee && ($0.dogID == dog.id || $0.dogID == nil) && $0.timestamp >= cutoff14Days }
    }

    private var dogWeights: [WeightEntryEntity] {
        allWeights.filter { $0.dogID == dog.id }
    }

    private var softOrLiquidCount: Int {
        recentPoops.filter { ($0.stoolScore ?? 0) >= 5 }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    reportSheetView
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)

                    if let renderedImage {
                        ShareLink(
                            item: Image(uiImage: renderedImage),
                            preview: SharePreview("\(dog.name) 近 14 天排泄与体重摘要", image: Image(uiImage: renderedImage))
                        ) {
                            Label("保存或发送给兽医", systemImage: "square.and.arrow.up")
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
            .navigationTitle("兽医就诊摘要（近 14 天）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear { renderImage() }
        }
    }

    private var reportSheetView: some View {
        let age = ExerciseGoalEngine.ageInfo(birthday: dog.birthday)
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(dog.name) · 近 14 天日常与肠胃摘要")
                        .font(.headline.bold())
                        .foregroundStyle(.black)
                    Text([dog.breed.isEmpty ? nil : dog.breed, age?.displayText, "生成于 \(ChineseFormat.fullDate(.now))"]
                        .compactMap { $0 }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.gray)
                }
                Spacer()
                Image(systemName: "cross.case.fill")
                    .font(.title3)
                    .foregroundStyle(Color(hex: "#27855B")!)
            }

            Divider()

            HStack(spacing: 10) {
                summaryBox("最新体重", dogWeights.last.map { ChineseFormat.weight($0.kg) } ?? "未记录")
                summaryBox("14天便便", "\(recentPoops.count) 次")
                summaryBox("偏软/稀便(≥5分)", "\(softOrLiquidCount) 次", highlight: softOrLiquidCount > 0)
                summaryBox("14天遛狗", "\(recentWalks.count) 次")
            }

            // 便便记录明细（最多展示近 10 条）
            VStack(alignment: .leading, spacing: 6) {
                Text("近期便便记录（最新 10 条，1–7 性状标准）")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                if recentPoops.isEmpty {
                    Text("近 14 天暂无便便记录。")
                        .font(.caption)
                        .foregroundStyle(.gray)
                } else {
                    ForEach(recentPoops.prefix(10)) { ev in
                        HStack {
                            Text(ChineseFormat.dateTime(ev.timestamp))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.black)
                            Spacer()
                            if let score = ev.stoolScore, let info = StoolScoreInfo.info(for: score) {
                                Text(info.label)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(score >= 5 ? .orange : Color(hex: "#27855B")!)
                            } else {
                                Text("未评分").font(.caption).foregroundStyle(.gray)
                            }
                        }
                        if let note = ev.note, !note.isEmpty {
                            Text("备注：\(note)")
                                .font(.caption2)
                                .foregroundStyle(.gray)
                        }
                    }
                }
            }

            // 体重历史明细
            if !dogWeights.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("体重记录（最新 6 条）")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.black)
                    ForEach(dogWeights.reversed().prefix(6)) { w in
                        HStack {
                            Text(ChineseFormat.fullDate(w.date))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.black)
                            if let note = w.note, !note.isEmpty {
                                Text(note).font(.caption2).foregroundStyle(.gray)
                            }
                            Spacer()
                            Text(ChineseFormat.weight(w.kg))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.black)
                        }
                    }
                }
            }

            Divider()
            Text("说明：本摘要由主人使用「带狗去」本地记录生成，仅供参考沟通，不构成医疗诊断。14 天内另记录尿尿 \(recentPees.count) 次。")
                .font(.caption2)
                .foregroundStyle(.gray)
        }
        .padding(18)
    }

    private func summaryBox(_ title: String, _ value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption2).foregroundStyle(.gray)
            Text(value)
                .font(.caption.bold().monospacedDigit())
                .foregroundStyle(highlight ? .orange : .black)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: 8))
    }

    @MainActor
    private func renderImage() {
        let renderer = ImageRenderer(
            content: reportSheetView
                .frame(width: 390)
                .background(Color.white)
                .environment(\.locale, ChineseFormat.locale)
        )
        renderer.scale = 3.0
        renderedImage = renderer.uiImage
    }
}
