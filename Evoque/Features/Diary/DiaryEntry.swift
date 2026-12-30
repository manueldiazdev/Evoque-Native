import Foundation

struct DiaryEntry: Identifiable, Codable, Hashable {
    let id: String
    let ownerID: String
    let date: Date
    let photoPath: String
    var isBlurred: Bool
    var notes: String
    var products: [Product]

    // Store only the relative path. iOS can relocate the app container on update.
    var photoURL: URL {
        URL.documentsDirectory.appendingPathComponent(photoPath)
    }

    struct Product: Codable, Hashable {
        let id: String
        let name: String
        let price: Double
        let image: String
    }
}
