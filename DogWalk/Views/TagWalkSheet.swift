import HealthKit
import SwiftUI

struct TagWalkSheet: View {
    let workout: HKWorkout

    @EnvironmentObject private var store: WalkTagStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDogIDs: Set<UUID> = []
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("这次遛的是谁？") {
                    ForEach(store.dogs) { dog in
                        Button {
                            toggle(dog)
                        } label: {
                            HStack {
                                Text(dog.name)
                                Spacer()
                                if selectedDogIDs.contains(dog.id) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }

                Section("备注") {
                    TextField("比如：绕了公园两圈", text: $note, axis: .vertical)
                }

                Section {
                    Text("训练和路线已经保存在健康 App；这里只保存“这是遛狗”的标签和备注，不会写入健康。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("标记为遛狗")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let dogIDs = store.dogs
                            .filter { selectedDogIDs.contains($0.id) }
                            .map(\.id)
                        store.addTag(
                            workoutUUID: workout.uuid,
                            dogIDs: dogIDs,
                            note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
                        )
                        dismiss()
                    }
                    .disabled(selectedDogIDs.isEmpty)
                }
            }
            .onAppear {
                if selectedDogIDs.isEmpty, let first = store.dogs.first {
                    selectedDogIDs = [first.id]
                }
            }
        }
    }

    private func toggle(_ dog: Dog) {
        if selectedDogIDs.contains(dog.id) {
            selectedDogIDs.remove(dog.id)
        } else {
            selectedDogIDs.insert(dog.id)
        }
    }
}
