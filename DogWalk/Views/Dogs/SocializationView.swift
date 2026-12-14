import DogWalkCore
import SwiftData
import SwiftUI

struct SocializationView: View {
    let dog: DogEntity

    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \SocialItemEntity.sortOrder) private var items: [SocialItemEntity]
    @Query(sort: \SocialExposureEntity.date, order: .reverse) private var allExposures: [SocialExposureEntity]

    @State private var selectedCategory: String = "全部"
    @State private var loggingItem: SocialItemEntity?
    @State private var showAddCustomItem = false
    @State private var customTitle = ""
    @State private var customCategory = SocializationCatalog.categories.first ?? "人"

    private var dogExposures: [SocialExposureEntity] {
        allExposures.filter { $0.dogID == dog.id }
    }

    private var filteredItems: [SocialItemEntity] {
        if selectedCategory == "全部" { return items }
        return items.filter { $0.category == selectedCategory }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["全部"] + SocializationCatalog.categories, id: \.self) { cat in
                        Button {
                            selectedCategory = cat
                        } label: {
                            Text(cat)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedCategory == cat ? Color.accentColor : Color(.secondarySystemGroupedBackground), in: Capsule())
                                .foregroundStyle(selectedCategory == cat ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(Color(.systemGroupedBackground))

            List {
                Section {
                    let stage = ExerciseGoalEngine.socializationStage(birthday: dog.birthday)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stage.badgeText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.purple)
                        Text("点任意项目即可记录一次接触和狗狗反应，每项达到 3 次平静/好奇体验即亮起达标标记。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                ForEach(filteredItems) { item in
                    let exps = dogExposures.filter { $0.itemID == item.id }
                    let positiveCount = exps.filter { $0.reaction.isPositive }.count
                    let afraidCount = exps.filter { $0.reaction == .afraid }.count

                    Button {
                        loggingItem = item
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: positiveCount >= 3 ? "checkmark.seal.fill" : "circle")
                                .foregroundStyle(positiveCount >= 3 ? Color.accentColor : .secondary)
                                .font(.title3)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                HStack(spacing: 8) {
                                    Text(item.category)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    if let latest = exps.first {
                                        Text("最近：\(latest.reaction.displayName) · \(ChineseFormat.shortMonthDay(latest.date))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    if afraidCount > 0 {
                                        Text("曾紧张 \(afraidCount) 次")
                                            .font(.caption2)
                                            .foregroundStyle(.orange)
                                    }
                                }
                            }
                            Spacer()
                            Text("\(min(positiveCount, 3))/3")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background((positiveCount >= 3 ? Color.accentColor : Color.secondary).opacity(0.14), in: Capsule())
                                .foregroundStyle(positiveCount >= 3 ? Color.accentColor : .secondary)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle("\(dog.name) 社会化清单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddCustomItem = true
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $loggingItem) { item in
            LogSocialExposureSheet(dog: dog, item: item)
        }
        .alert("新增自定义社会化项", isPresented: $showAddCustomItem) {
            TextField("例如：扫地机器人 / 地铁站口", text: $customTitle)
            Button("添加") {
                let trimmed = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let order = (items.map(\.sortOrder).max() ?? 40) + 1
                context.insert(SocialItemEntity(category: customCategory, title: trimmed, builtin: false, sortOrder: order))
                try? context.save()
                session.afterDataChanged(context: context)
                customTitle = ""
            }
            Button("取消", role: .cancel) { customTitle = "" }
        }
    }
}

struct LogSocialExposureSheet: View {
    let dog: DogEntity
    let item: SocialItemEntity

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @State private var reaction: SocialReaction = .calm
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("接触项：\(item.title)（\(item.category)）") {
                    Picker("狗狗反应", selection: $reaction) {
                        ForEach(SocialReaction.allCases) { r in
                            Text(r.displayName).tag(r)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("备注（可选，例如：离 2 米看了几秒很淡定）", text: $note)
                }
            }
            .navigationTitle("记录社会化体验")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        context.insert(SocialExposureEntity(
                            dogID: dog.id,
                            itemID: item.id,
                            date: .now,
                            reaction: reaction,
                            walkID: session.isRecording ? session.activeWalkID : nil,
                            note: note.isEmpty ? nil : note
                        ))
                        try? context.save()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
