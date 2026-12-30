import SwiftUI

@MainActor
final class RoutineViewModel: ObservableObject {
    @Published var draft = RoutineDraft() {
        didSet {
            saved = false
            error = nil
        }
    }
    @Published var serverURL = RoutineConnection.defaultServerURL
    @Published var token = ""
    @Published var expandedID: String?
    @Published private(set) var connection: RoutineConnection?
    @Published private(set) var editingServer = false
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    @Published private(set) var saved = false
    @Published private(set) var entries: [RoutineEntry] = []
    @Published private(set) var historyError: String?
    @Published private(set) var fetchingHistory = false
    @Published private(set) var historyRevision = 0
    @Published private var pending: PendingRoutine?

    private let accountID: String
    private let service: RoutineService

    init(accountID: String, service: RoutineService = .shared) {
        self.accountID = accountID
        self.service = service
    }

    var retrying: Bool { pending.map(draft.matches) ?? false }

    func restore() async {
        guard !loaded else { return }
        do {
            if let pairing = try await service.load(accountID: accountID) {
                apply(pairing)
                if let pending = pairing.pending { draft = RoutineDraft(restoring: pending) }
            } else {
                editingServer = true
            }
        } catch {
            editingServer = true
            self.error = error.localizedDescription
        }
        loaded = true
    }

    private func apply(_ pairing: RoutinePairing) {
        connection = pairing.connection
        serverURL = pairing.connection.baseURL.absoluteString
        token = pairing.connection.token
        pending = pairing.pending
        error = pairing.recoveryMessage
    }

    func editServer() {
        error = nil
        editingServer = true
    }

    func cancelServerEdit() {
        guard let connection else { return }
        serverURL = connection.baseURL.absoluteString
        token = connection.token
        error = nil
        editingServer = false
    }

    func pair() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        do {
            let result = try await service.pair(accountID: accountID, serverURL: serverURL, token: token)
            let paired = result.pairing.connection
            if connection != paired {
                draft = result.pairing.pending.map(RoutineDraft.init(restoring:)) ?? RoutineDraft()
            }
            apply(result.pairing)
            entries = result.entries
            expandedID = nil
            historyError = nil
            editingServer = false
            refreshHistory()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func disconnect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await service.disconnect(accountID: accountID)
            connection = nil
            pending = nil
            token = ""
            entries = []
            historyError = nil
            expandedID = nil
            draft = RoutineDraft()
            editingServer = true
        } catch {
            self.error = error.localizedDescription
        }
    }

    func submit(diary: [DiaryEntry]) async {
        guard !busy, let connection else { return }
        saved = false
        error = nil
        if let reason = draft.validationError {
            error = reason
            return
        }
        busy = true
        defer { busy = false }

        do {
            let attempt: PendingRoutine
            if let pending, draft.matches(pending) {
                // Retry the exact saved bytes even if an original diary photo was deleted.
                attempt = pending
            } else {
                let photoURLs = draft.photoIDs.compactMap { id in diary.first { $0.id == id }?.photoURL }
                guard photoURLs.count == draft.photoIDs.count else {
                    error = "A selected diary photo is missing. Update your photo selection."
                    return
                }
                attempt = try await service.prepare(
                    accountID: accountID, connection: connection, period: draft.period,
                    products: draft.products, notes: draft.trimmedNotes,
                    photoIDs: draft.photoIDs, photoURLs: photoURLs
                )
                pending = attempt
            }
            let entry = try await service.submit(accountID: accountID, connection: connection, pending: attempt)
            entries.removeAll { $0.id == entry.id }
            entries.insert(entry, at: 0)
            expandedID = entry.id
            pending = nil
            draft = RoutineDraft(period: draft.period)
            saved = true
            refreshHistory()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func refreshHistory() { historyRevision += 1 }

    /// The view owns this task so leaving the screen or backgrounding the app stops polling.
    func monitorHistory() async {
        guard let connection, !editingServer else { return }
        let revision = historyRevision
        var trackingJobs = hasActiveJobs
        fetchingHistory = true
        defer {
            if revision == historyRevision && !Task.isCancelled { fetchingHistory = false }
        }
        while !Task.isCancelled, revision == historyRevision {
            let delay: UInt64
            do {
                let latest = try await service.history(connection: connection)
                guard !Task.isCancelled, revision == historyRevision, !editingServer else { return }
                entries = latest
                historyError = nil
                trackingJobs = hasActiveJobs
                guard trackingJobs else { return }
                delay = 3
            } catch {
                guard !Task.isCancelled, revision == historyRevision, !editingServer else { return }
                historyError = error.localizedDescription
                guard trackingJobs else { return }
                delay = 10
            }
            fetchingHistory = false
            do {
                try await Task.sleep(nanoseconds: delay * 1_000_000_000)
            } catch {
                return
            }
        }
    }

    private var hasActiveJobs: Bool {
        entries.contains { $0.status == .queued || $0.status == .processing }
    }
}
