import DogWalkCore
import SwiftData
import SwiftUI

struct ImportReviewSheet: View {
    let preview: ImportPreviewSummary

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(WalkSessionManager.self) private var session

    @Query(sort: \DogEntity.createdAt) private var dogs: [DogEntity]
    @Query(sort: \WalkerEntity.createdAt) private var walkers: [WalkerEntity]

    @State private var selectedDogIDs: Set<UUID> = []
    @State private var selectedWalkerID: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section("文件概览") {
                    LabeledContent("文件名", value: preview.sourceFilename)
                    LabeledContent("新增遛狗记录", value: "\(preview.newWalkCount) 条")
                    if preview.duplicateWalkCount > 0 {
                        LabeledContent("自动跳过重复", value: "\(preview.duplicateWalkCount) 条")
                            .foregroundStyle(.secondary)
                    }
                    if !preview.envelope.weights.isEmpty {
                        LabeledContent("包含体重记录", value: "\(preview.envelope.weights.count) 条")
                    }
                    if !preview.envelope.trips.isEmpty {
                        LabeledContent("包含旅行日记", value: "\(preview.envelope.trips.count) 篇")
                    }
                }

                Section("指定归属（适合代遛 GPX / 他人分享记录）") {
                    Picker("遛狗人", selection: $selectedWalkerID) {
                        Text("保留文件内原署名").tag(Optional<UUID>.none)
                        ForEach(walkers) { w in
                            Text(w.name).tag(Optional(w.id))
                        }
                    }

                    ForEach(dogs) { dog in
                        Button {
                            if selectedDogIDs.contains(dog.id) {
                                selectedDogIDs.remove(dog.id)
                            } else {
                                selectedDogIDs.insert(dog.id)
                            }
                        } label: {
                            HStack {
                                Text(dog.name).foregroundStyle(.primary)
                                Spacer()
                                if selectedDogIDs.contains(dog.id) {
                                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("导入确认")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let firstDog = dogs.first {
                    selectedDogIDs = [firstDog.id]
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认导入") {
                        let overrideWalker = walkers.first { $0.id == selectedWalkerID }
                        let count = TransferImportExportService.commitImport(
                            envelope: preview.envelope,
                            overrideDogIDs: selectedDogIDs.isEmpty ? nil : Array(selectedDogIDs),
                            overrideWalker: overrideWalker,
                            context: context
                        )
                        session.statusBanner = "已导入 \(count) 条新遛狗记录"
                        session.afterDataChanged(context: context)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
