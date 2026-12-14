import DogWalkCore
import SwiftData
import SwiftUI

struct SocializationView: View {
    let dog: DogEntity

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \SocialItemEntity.sortOrder) private var items: [SocialItemEntity]
    @Query(sort: \SocialExposureEntity.date, order: .reverse) private var allExposures: [SocialExposureEntity]

    @State private var selectedCategory: String = "全部"
    @State private var loggingItem: SocialItemEntity?
    @State private var showAddCustomSheet = false
    @State private var customItemToDelete: SocialItemEntity?

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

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
                                .background(selectedCategory == cat ? palette.accent : palette.card, in: Capsule())
                                .foregroundStyle(selectedCategory == cat ? palette.onAccent : palette.primaryText)
                                .overlay(Capsule().stroke(palette.cardBorder, lineWidth: selectedCategory == cat ? 0 : 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(palette.canvas)

            List {
                Section {
                    let stage = ExerciseGoalEngine.socializationStage(birthday: dog.birthday)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stage.badgeText)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.purple)
                        Text("点任意项目即可记录一次接触或管理历史打卡；每项达到 3 次平静/好奇体验即亮起达标标记。")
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
                                .foregroundStyle(positiveCount >= 3 ? palette.accent : .secondary)
                                .font(.title3)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(.primary)
                                    if !item.builtin {
                                        Text("自定义")
                                            .font(.caption2)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(palette.innerChip, in: Capsule())
                                            .foregroundStyle(.secondary)
                                    }
                                }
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
                                .background((positiveCount >= 3 ? palette.accent : Color.secondary).opacity(0.14), in: Capsule())
                                .foregroundStyle(positiveCount >= 3 ? palette.accent : .secondary)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if !item.builtin {
                            Button(role: .destructive) {
                                customItemToDelete = item
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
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
                    showAddCustomSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增自定义社会化项目")
            }
        }
        .sheet(item: $loggingItem) { item in
            LogSocialExposureSheet(dog: dog, item: item)
        }
        .sheet(isPresented: $showAddCustomSheet) {
            AddCustomSocialItemSheet(
                defaultCategory: selectedCategory == "全部" ? (SocializationCatalog.categories.first ?? "人") : selectedCategory,
                nextSortOrder: (items.map(\.sortOrder).max() ?? 40) + 1
            )
        }
        .confirmationDialog(
            "删除自定义项目「\(customItemToDelete?.title ?? "")」？",
            isPresented: Binding(
                get: { customItemToDelete != nil },
                set: { if !$0 { customItemToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let target = customItemToDelete {
                    for exp in allExposures where exp.itemID == target.id {
                        context.delete(exp)
                    }
                    context.delete(target)
                    _ = PersistenceHelper.save(context)
                    session.syncDogsCatalogToWatch()
                    session.afterDataChanged(context: context)
                    customItemToDelete = nil
                }
            }
            Button("取消", role: .cancel) { customItemToDelete = nil }
        }
    }
}

struct AddCustomSocialItemSheet: View {
    let defaultCategory: String
    let nextSortOrder: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @State private var title = ""
    @State private var category = "人"

    var body: some View {
        NavigationStack {
            Form {
                Section("自定义社会化接触项") {
                    TextField("例如：扫地机器人 / 地铁站口 / 电梯镜子", text: $title)
                    Picker("所属分类", selection: $category) {
                        ForEach(SocializationCatalog.categories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                    }
                }
            }
            .navigationTitle("新增自定义项目")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                category = defaultCategory
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        context.insert(SocialItemEntity(category: category, title: trimmed, builtin: false, sortOrder: nextSortOrder))
                        _ = PersistenceHelper.save(context)
                        session.syncDogsCatalogToWatch()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct LogSocialExposureSheet: View {
    let dog: DogEntity
    let item: SocialItemEntity

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \SocialExposureEntity.date, order: .reverse) private var allExposures: [SocialExposureEntity]

    @State private var reaction: SocialReaction = .calm
    @State private var note = ""

    private var itemHistory: [SocialExposureEntity] {
        allExposures.filter { $0.dogID == dog.id && $0.itemID == item.id }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("新增接触记录：\(item.title)（\(item.category)）") {
                    Picker("狗狗反应", selection: $reaction) {
                        ForEach(SocialReaction.allCases) { r in
                            Text(r.displayName).tag(r)
                        }
                    }
                    .pickerStyle(.segmented)
                    TextField("备注（可选，例如：离 2 米看了几秒很淡定）", text: $note)
                }

                if !itemHistory.isEmpty {
                    Section("历史记录（左滑可撤销误点，共 \(itemHistory.count) 次）") {
                        ForEach(itemHistory) { exp in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(exp.reaction.displayName)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(exp.reaction.isPositive ? Color.accentColor : .orange)
                                    if let expNote = exp.note, !expNote.isEmpty {
                                        Text(expNote)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(ChineseFormat.dateTime(exp.date))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                context.delete(itemHistory[idx])
                            }
                            _ = PersistenceHelper.save(context)
                            session.afterDataChanged(context: context)
                        }
                    }
                }
            }
            .navigationTitle("记录社会化体验")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        context.insert(SocialExposureEntity(
                            dogID: dog.id,
                            itemID: item.id,
                            date: .now,
                            reaction: reaction,
                            walkID: session.isRecording ? session.activeWalkID : nil,
                            note: trimmed.isEmpty ? nil : trimmed
                        ))
                        _ = PersistenceHelper.save(context)
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
