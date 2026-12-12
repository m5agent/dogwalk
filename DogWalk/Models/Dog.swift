import Foundation

struct Dog: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var breed: String?
    var createdAt: Date

    init(id: UUID = UUID(), name: String, breed: String? = nil, createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.breed = breed
        self.createdAt = createdAt
    }
}
