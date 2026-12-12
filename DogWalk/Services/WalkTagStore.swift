import Foundation

@MainActor
final class WalkTagStore: ObservableObject {
    @Published private(set) var dogs: [Dog] = []
    @Published private(set) var tags: [WalkTag] = []

    private struct StoreFile: Codable {
        var dogs: [Dog]
        var tags: [WalkTag]
    }

    private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("DogWalk", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("store.json")

        load()

        if dogs.isEmpty {
            dogs = [Dog(name: "我的狗")]
            save()
        }
    }

    func isTagged(_ workoutUUID: UUID) -> Bool {
        tags.contains { $0.workoutUUID == workoutUUID }
    }

    func tag(for workoutUUID: UUID) -> WalkTag? {
        tags.first { $0.workoutUUID == workoutUUID }
    }

    func addTag(workoutUUID: UUID, dogIDs: [UUID], note: String?) {
        guard !isTagged(workoutUUID), !dogIDs.isEmpty else { return }
        tags.append(WalkTag(workoutUUID: workoutUUID, dogIDs: dogIDs, note: note))
        tags.sort { $0.taggedAt > $1.taggedAt }
        save()
    }

    func removeTag(workoutUUID: UUID) {
        tags.removeAll { $0.workoutUUID == workoutUUID }
        save()
    }

    func addDog(name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        dogs.append(Dog(name: trimmed))
        save()
    }

    func deleteDog(_ dog: Dog) {
        dogs.removeAll { $0.id == dog.id }
        for index in tags.indices {
            tags[index].dogIDs.removeAll { $0 == dog.id }
        }
        tags.removeAll { $0.dogIDs.isEmpty }
        save()
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: fileURL),
            let file = try? JSONDecoder().decode(StoreFile.self, from: data)
        else {
            return
        }
        dogs = file.dogs
        tags = file.tags
    }

    private func save() {
        let file = StoreFile(dogs: dogs, tags: tags)
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: fileURL, options: [.atomic])
    }
}
