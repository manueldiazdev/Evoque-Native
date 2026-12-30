import Foundation

/// Imports Redux's diary slice in place. Its photos are already in Documents.
enum LegacyDiary {
    private struct Slice: Decodable {
        let entries: [Entry]
    }

    private struct Entry: Decodable {
        let id: String
        let ownerId: String?
        let date: String
        let selfiePhotoPath: String
        let isBlurred: Bool?
        let description: String?
        let products: [DiaryEntry.Product]?
    }

    static func entries(from data: Data) throws -> [DiaryEntry] {
        let slice = try JSONDecoder().decode(Slice.self, from: data)
        let dates = ISO8601DateFormatter()
        let fractionalDates = ISO8601DateFormatter()
        fractionalDates.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return try slice.entries.map { entry in
            guard let date = fractionalDates.date(from: entry.date) ?? dates.date(from: entry.date),
                  let path = relativePhotoPath(entry.selfiePhotoPath) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            // Before provider sign-in was available, only Test Login could create photos.
            return DiaryEntry(id: entry.id, ownerID: entry.ownerId ?? "dev:test", date: date,
                              photoPath: path, isBlurred: entry.isBlurred ?? false,
                              notes: entry.description ?? "", products: entry.products ?? [])
        }
    }

    private static func relativePhotoPath(_ storedPath: String) -> String? {
        let relativePath: String
        if let documents = storedPath.range(of: "/Documents/", options: .backwards) {
            relativePath = String(storedPath[documents.upperBound...])
        } else {
            relativePath = storedPath
        }
        // Accept both historical filename layouts, without following paths outside Documents.
        let pattern = #"^(diary-photos/photo_[a-zA-Z0-9_-]+\.jpg|photo_[0-9]+\.jpg)$"#
        guard relativePath.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return relativePath
    }
}
