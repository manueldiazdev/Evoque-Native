import Foundation
import Combine

@MainActor
final class DiaryViewModel: ObservableObject {
    @Published private(set) var entries: [DiaryEntry] = []
    @Published private(set) var isLoading = true
    @Published private(set) var errorMessage: String?

    private let accountID: String
    private let store: DiaryStore

    init(accountID: String, store: DiaryStore = .shared) {
        self.accountID = accountID
        self.store = store
    }

    func load() async {
        defer { isLoading = false }
        do {
            entries = try await store.entries(for: accountID)
            errorMessage = nil
        } catch {
            errorMessage = "Couldn’t open your diary. \(error.localizedDescription)"
        }
    }

    func savePhoto(_ jpegData: Data) async throws -> DiaryEntry {
        let entry = try await store.savePhoto(jpegData, for: accountID)
        await load()
        return entry
    }

    func toggleBlur() async {
        do {
            try await store.toggleBlur(for: accountID)
            await load()
        } catch {
            errorMessage = "Couldn’t change the photo previews. \(error.localizedDescription)"
        }
    }
}
