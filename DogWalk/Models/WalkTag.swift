import Foundation

struct WalkTag: Codable, Identifiable, Hashable {
    var id: UUID { workoutUUID }

    let workoutUUID: UUID
    var dogIDs: [UUID]
    var note: String?
    var taggedAt: Date

    init(workoutUUID: UUID, dogIDs: [UUID], note: String? = nil, taggedAt: Date = .now) {
        self.workoutUUID = workoutUUID
        self.dogIDs = dogIDs
        self.note = note
        self.taggedAt = taggedAt
    }
}
