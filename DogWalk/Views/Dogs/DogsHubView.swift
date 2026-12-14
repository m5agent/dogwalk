import Charts
import DogWalkCore
import PhotosUI
import SwiftData
import SwiftUI

struct DogsHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WeightEntryEntity.date) private var allWeights: [WeightEntryEntity]
    @Query(sort: \SocialItemEntity.sortOrder) private var socialItems: [SocialItemEntity]
    @Query(sort: \SocialExposureEntity.date, order: .reverse) private var allExposures: [SocialExposureEntity]

    @State private var showAddDogSheet = false
    @State private var editingDog: DogEntity?
    @State private var showAddWeightSheet = false
    @State private var showVetSummarySheet = false

    private var palette: DogWalkThemePalette {
        DogWalkThemePalette.resolve(spec: settings.uiLayout, systemScheme: colorScheme)
    }

    private var activeDog: DogEntity? {
        dogs.first { $0.id == settings.selectedDogID } ?? dogs.first
    }

    private var dogWeights: [WeightEntryEntity] {
        guard let dogID = activeDog?.id else { return [] }
        return allWeights.filter { $0.dogID == dogID }
    }

    private var dogExposures: [SocialExposureEntity] {
        guard let dogID = activeDog?.id else { return [] }
        return allExposures.filter { $0.dogID == dogID }
    }

    private var completedSocialCount: Int {
        let positiveByItem = Dictionary(grouping: dogExposures.filter { $0.reaction.isPositive }, by: \.itemID)
        return socialItems.filter { (positiveByItem[$0.id]?.count ?? 0) >= 3 }.count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let dog = activeDog {
                        dogProfileCard(dog)
                        guidanceCard(dog)
                        weightCard(dog)
                        socializationOverviewCard(dog)
                        vetReportCard(dog)
                    } else {
                        VStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(palette.accent.opacity(0.14))
                                    .frame(width: 68, height: 68)
                                Image(systemName: "pawprint.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(palette.accent)
                            }
                            Text("还没有狗狗档案")
                                .font(.headline)
                                .foregroundStyle(palette.primaryText)
                            Text("添加你的第一只狗狗后，可记录体重曲线、40 项社会化清单、幼犬运动保护与就诊摘要。")
                                .font(.caption)
                                .foregroundStyle(palette.secondaryText)
                                .multilineTextAlignment(.center)
                            Button {
                                showAddDogSheet = true
                            } label: {
                                Label("添加第一只狗狗", systemImage: "plus.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 11)
                                    .background(palette.accent, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                        .padding(.horizontal, 16)
                        .warmCard(palette)
                    }
                }
                .padding(16)
            }
            .background(palette.canvas.ignoresSafeArea())
            .navigationTitle("狗狗")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddDogSheet = true
                    } label: {
                        Label("添加狗狗", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddDogSheet) {
                DogEditorSheet(dog: nil)
            }
            .sheet(item: $editingDog) { dog in
                DogEditorSheet(dog: dog)
            }
            .sheet(isPresented: $showAddWeightSheet) {
                if let dog = activeDog {
                    AddWeightSheet(dog: dog)
                }
            }
            .sheet(isPresented: $showVetSummarySheet) {
                if let dog = activeDog {
                    VetSummarySheet(dog: dog)
                }
            }
        }
    }

    private func dogProfileCard(_ dog: DogEntity) -> some View {
        let age = ExerciseGoalEngine.ageInfo(birthday: dog.birthday)
        return VStack(spacing: 12) {
            if dogs.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(dogs) { item in
                            Button {
                                settings.selectedDogID = item.id
                                session.syncDogsCatalogToWatch()
                                session.refreshWidgetSnapshot(context: context)
                            } label: {
                                Text(item.name)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(item.id == dog.id ? Color.accentColor : Color(.tertiarySystemGroupedBackground), in: Capsule())
                                    .foregroundStyle(item.id == dog.id ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            HStack(spacing: 14) {
                DogAvatarCircle(dog: dog, size: 68)
                VStack(alignment: .leading, spacing: 4) {
                    Text(dog.name)
                        .font(.title2.bold())
                    Text([dog.breed.isEmpty ? nil : dog.breed, age?.displayText, dog.energyLevel.shortName]
                        .compactMap { $0 }
                        .joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let birthday = dog.birthday {
                        Text("生日：\(ChineseFormat.fullDate(birthday))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("编辑") {
                    editingDog = dog
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .warmCard(palette)
    }

    private func guidanceCard(_ dog: DogEntity) -> some View {
        let guide = ExerciseGoalEngine.guidance(for: dog.toDTO())
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("遛狗时长参考", systemImage: "figure.walk.motion")
                    .font(.headline)
                Spacer()
                Text(guide.isPuppyProtectionMode ? "幼犬保护" : "成犬目标")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
            }
            Text(guide.explanation)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .warmCard(palette, padding: 14)
    }

    private func weightCard(_ dog: DogEntity) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("体重记录", systemImage: "scalemass")
                    .font(.headline)
                Spacer()
                if let latest = dogWeights.last {
                    Text(ChineseFormat.weight(latest.kg))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }
                Button {
                    showAddWeightSheet = true
                } label: {
                    Label("记一次", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.medium))
                }
            }

            if dogWeights.count >= 2 {
                Chart(dogWeights) { entry in
                    LineMark(
                        x: .value("日期", entry.date),
                        y: .value("体重", entry.kg)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Color.accentColor)

                    AreaMark(
                        x: .value("日期", entry.date),
                        y: .value("体重", entry.kg)
                    )
                    .foregroundStyle(Color.accentColor.opacity(0.12))

                    PointMark(
                        x: .value("日期", entry.date),
                        y: .value("体重", entry.kg)
                    )
                    .foregroundStyle(Color.accentColor)
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let d = value.as(Date.self) {
                                Text(ChineseFormat.shortMonthDay(d))
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let kg = value.as(Double.self) {
                                Text(String(format: "%.1f kg", kg))
                            }
                        }
                    }
                }
                .frame(height: 170)
            } else if let only = dogWeights.first {
                Text("已记录 1 条（\(ChineseFormat.fullDate(only.date)) · \(ChineseFormat.weight(only.kg))），再记一次即可生成生长曲线。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("还没有体重记录，幼犬期每周称一次最直观。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !dogWeights.isEmpty {
                Divider()
                ForEach(dogWeights.reversed().prefix(4)) { entry in
                    HStack {
                        Text(ChineseFormat.fullDate(entry.date))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let note = entry.note, !note.isEmpty {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(ChineseFormat.weight(entry.kg))
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Button(role: .destructive) {
                            context.delete(entry)
                            try? context.save()
                            session.afterDataChanged(context: context)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                        }
                    }
                }
            }
        }
        .warmCard(palette, padding: 14)
    }

    private func socializationOverviewCard(_ dog: DogEntity) -> some View {
        let stage = ExerciseGoalEngine.socializationStage(birthday: dog.birthday)
        let total = max(1, socialItems.count)
        return NavigationLink {
            SocializationView(dog: dog)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("社会化清单", systemImage: "sparkles")
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(completedSocialCount) / \(total) 项达标")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }

                Text(stage.badgeText)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.12), in: Capsule())
                    .foregroundStyle(.purple)

                ProgressView(value: Double(completedSocialCount) / Double(total))
                    .tint(.purple)

                Text("每项累计 3 次正向接触（平静 / 好奇）即视为达标，可点击进入逐项记录或新增自定义项目。")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
            }
            .warmCard(palette, padding: 14)
        }
        .buttonStyle(.plain)
    }

    private func vetReportCard(_ dog: DogEntity) -> some View {
        Button {
            showVetSummarySheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "cross.case.fill")
                    .font(.title3)
                    .foregroundStyle(palette.accent)
                    .frame(width: 36, height: 36)
                    .background(palette.accent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text("导出兽医就诊摘要（近 14 天）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryText)
                    Text("一页汇总近期排便频次、1–7 性状与体重走势，方便换粮观察或去医院沟通。")
                        .font(.caption2)
                        .foregroundStyle(palette.secondaryText)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }
            .warmCard(palette, padding: 14)
        }
        .buttonStyle(.plain)
    }
}

struct DogEditorSheet: View {
    let dog: DogEntity?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppSettingsStore.self) private var settings
    @Environment(WalkSessionManager.self) private var session

    @State private var name = ""
    @State private var breed = ""
    @State private var hasBirthday = true
    @State private var birthday = Date()
    @State private var energyLevel: EnergyLevel = .medium
    @State private var useCustomGoal = false
    @State private var customDailyGoal = 30
    @State private var avatarItem: PhotosPickerItem?
    @State private var avatarData: Data?

    var body: some View {
        NavigationStack {
            Form {
                Section("照片与基本信息") {
                    HStack(spacing: 14) {
                        Group {
                            if let avatarData, let ui = UIImage(data: avatarData) {
                                Image(uiImage: ui).resizable().scaledToFill()
                            } else {
                                ZStack {
                                    Color.accentColor.opacity(0.14)
                                    Image(systemName: "pawprint.fill").font(.title).foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                        .frame(width: 60, height: 60)
                        .clipShape(Circle())

                        PhotosPicker(selection: $avatarItem, matching: .images) {
                            Text("选择狗狗真实照片作头像")
                        }
                    }
                    TextField("名字（如：豆包、可乐）", text: $name)
                    TextField("品种（如：柯基、柴犬、边牧）", text: $breed)
                    Toggle("记录生日（用于自动计算幼犬保护与窗口期）", isOn: $hasBirthday)
                    if hasBirthday {
                        DatePicker("生日", selection: $birthday, in: ...Date(), displayedComponents: .date)
                    }
                }
                Section("运动量参考") {
                    Picker("品种能量等级", selection: $energyLevel) {
                        ForEach(EnergyLevel.allCases) { level in
                            Text(level.displayName).tag(level)
                        }
                    }
                    Toggle("自定义每日目标时长", isOn: $useCustomGoal)
                    if useCustomGoal {
                        Stepper("每日目标：\(customDailyGoal) 分钟", value: $customDailyGoal, in: 10...240, step: 5)
                    }
                }
            }
            .navigationTitle(dog == nil ? "添加狗狗" : "编辑档案")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let dog {
                    name = dog.name
                    breed = dog.breed
                    hasBirthday = dog.birthday != nil
                    birthday = dog.birthday ?? Date()
                    energyLevel = dog.energyLevel
                    avatarData = dog.avatarData
                    if let g = dog.customDailyGoalMinutes {
                        useCustomGoal = true
                        customDailyGoal = g
                    }
                }
            }
            .onChange(of: avatarItem) { _, newItem in
                Task {
                    if let raw = try? await newItem?.loadTransferable(type: Data.self),
                       let ui = UIImage(data: raw),
                       let compressed = ui.jpegData(compressionQuality: 0.75) {
                        avatarData = compressed
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let finalName = trimmed.isEmpty ? "小狗" : trimmed
                        if let dog {
                            dog.name = finalName
                            dog.breed = breed
                            dog.birthday = hasBirthday ? birthday : nil
                            dog.energyLevel = energyLevel
                            dog.customDailyGoalMinutes = useCustomGoal ? customDailyGoal : nil
                            dog.avatarData = avatarData
                        } else {
                            let newDog = DogEntity(
                                name: finalName,
                                breed: breed,
                                birthday: hasBirthday ? birthday : nil,
                                energyLevel: energyLevel,
                                customDailyGoalMinutes: useCustomGoal ? customDailyGoal : nil,
                                avatarData: avatarData
                            )
                            context.insert(newDog)
                            settings.selectedDogID = newDog.id
                        }
                        try? context.save()
                        session.syncDogsCatalogToWatch()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}

struct AddWeightSheet: View {
    let dog: DogEntity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @State private var date = Date()
    @State private var kgText = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("记录 \(dog.name) 体重") {
                    DatePicker("日期", selection: $date, displayedComponents: .date)
                    HStack {
                        Text("体重（kg）")
                        Spacer()
                        TextField("例如 4.2", text: $kgText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 110)
                    }
                    TextField("备注（可选，如：驱虫前称重）", text: $note)
                }
            }
            .navigationTitle("记录体重")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let kg = Double(kgText.replacingOccurrences(of: ",", with: ".")), kg > 0 else { return }
                        context.insert(WeightEntryEntity(dogID: dog.id, date: date, kg: kg, note: note.isEmpty ? nil : note))
                        try? context.save()
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled((Double(kgText.replacingOccurrences(of: ",", with: ".")) ?? 0) <= 0)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
