import Foundation

/// Serializes captures and index updates across account changes and camera presentations.
actor DiaryStore {
    static let shared = DiaryStore()

    private let documents: URL
    private let indexURL: URL
    private let fileManager = FileManager.default

    init(documents: URL = .documentsDirectory, support: URL = .applicationSupportDirectory) {
        self.documents = documents
        self.indexURL = support.appendingPathComponent("Evoque/diary.json")
    }

    func entries(for accountID: String) throws -> [DiaryEntry] {
        try readIndex()
            .filter { $0.ownerID == accountID }
            .sorted { $0.date > $1.date }
    }

    func savePhoto(_ jpeg: Data, for accountID: String) throws -> DiaryEntry {
        guard !accountID.isEmpty else { throw DiaryError.accountRequired }
        guard !jpeg.isEmpty else { throw DiaryError.emptyPhoto }
        var entries = try readIndex()
        let id = UUID().uuidString
        let entry = DiaryEntry(id: id, ownerID: accountID, date: Date(),
                               photoPath: "diary-photos/photo_\(id).jpg",
                               isBlurred: false, notes: "", products: [])
        let file = documents.appendingPathComponent(entry.photoPath)
        var directory = file.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        try jpeg.write(to: file, options: [.atomic, .completeFileProtection])
        entries.append(entry)
        do {
            try writeIndex(entries)
        } catch {
            try? fileManager.removeItem(at: file)
            throw error
        }
        return entry
    }

    func toggleBlur(for accountID: String) throws {
        var entries = try readIndex()
        for i in entries.indices where entries[i].ownerID == accountID {
            entries[i].isBlurred.toggle()
        }
        try writeIndex(entries)
    }

    private func readIndex() throws -> [DiaryEntry] {
        do {
            let data = try Data(contentsOf: indexURL)
            return try JSONDecoder().decode([DiaryEntry].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            let oldStore = LegacyEvoqueStore(documentsDirectory: documents)
            let data = try oldStore.reduxSlice(named: "diary")
            let entries = try data.map(LegacyDiary.entries(from:)) ?? []
            try writeIndex(entries)
            return entries
        }
    }

    private func writeIndex(_ entries: [DiaryEntry]) throws {
        try fileManager.createDirectory(at: indexURL.deletingLastPathComponent(),
                                        withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: indexURL, options: [.atomic, .completeFileProtection])
    }
}

private enum DiaryError: LocalizedError {
    case emptyPhoto
    case accountRequired

    var errorDescription: String? {
        switch self {
        case .emptyPhoto: return "The camera returned an empty photo. Take the photo again."
        case .accountRequired: return "Sign in to save a diary photo."
        }
    }
}
