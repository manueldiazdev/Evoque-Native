import Foundation

protocol RoutinePairingStorage: Sendable {
    func read(account: String) throws -> Data?
    func write(_ data: Data, account: String) throws
}

extension KeychainStore: RoutinePairingStorage {}

/// Serializes changes to an account's pairing and its upload. Network awaits
/// can overlap, so acknowledgements must match the current snapshot as well.
actor RoutineService {
    static let shared = RoutineService()

    private struct Record: Codable {
        let connection: RoutineConnection?
        let snapshotID: UUID?
    }

    private let storage: RoutinePairingStorage
    private let outbox: RoutineOutbox
    private let api: RoutineAPI
    private let legacy: @Sendable (String) throws -> Data?

    init() {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let documents = files.urls(for: .documentDirectory, in: .userDomainMask)[0]
        storage = KeychainStore(service: "com.evoque.routine-pairings")
        outbox = RoutineOutbox(directory: support.appendingPathComponent("RoutineUploads"), documents: documents)
        api = RoutineAPI()
        legacy = { try LegacyEvoqueStore(documentsDirectory: documents).routinePairing(accountID: $0) }
    }

    init(storage: RoutinePairingStorage, outbox: RoutineOutbox, api: RoutineAPI,
         legacy: @escaping @Sendable (String) throws -> Data? = { _ in nil }) {
        self.storage = storage
        self.outbox = outbox
        self.api = api
        self.legacy = legacy
    }

    func load(accountID: String) throws -> RoutinePairing? {
        let saved = try record(for: accountID)
        outbox.clean(accountID: accountID, keeping: saved.snapshotID)
        guard let connection = saved.connection else { return nil }
        return try pairing(connection, snapshotID: saved.snapshotID, accountID: accountID)
    }

    func pair(accountID: String, serverURL: String, token: String) async throws
        -> (pairing: RoutinePairing, entries: [RoutineEntry]) {
        let proposed = try RoutineConnection(serverURL: serverURL, token: token)
        let original = try storedRecord(for: accountID)
        let history = try await api.history(proposed)
        try Task.checkCancellation()
        let current = try storedRecord(for: accountID)
        guard current?.connection == original?.connection else {
            throw RoutineError("Your diary connection changed. Open its current settings and try again.")
        }
        if let current, current.connection == proposed {
            return (try pairing(proposed, snapshotID: current.snapshotID, accountID: accountID), history)
        }
        try write(Record(connection: proposed, snapshotID: nil), accountID: accountID)
        outbox.clean(accountID: accountID, keeping: nil)
        return (RoutinePairing(connection: proposed, pending: nil), history)
    }

    func disconnect(accountID: String) throws {
        // The empty record also marks the old MMKV pairing as intentionally forgotten.
        try write(Record(connection: nil, snapshotID: nil), accountID: accountID)
        outbox.clean(accountID: accountID, keeping: nil)
    }

    func history(connection: RoutineConnection) async throws -> [RoutineEntry] {
        try await api.history(connection)
    }

    func prepare(accountID: String, connection: RoutineConnection, period: RoutinePeriod,
                 products: [RoutineProduct], notes: String, photoIDs: [String], photoURLs: [URL]) throws -> PendingRoutine {
        guard let paired = try load(accountID: accountID), paired.connection == connection else {
            throw RoutineError("Reconnect to this diary before submitting.")
        }
        guard (1...3).contains(photoIDs.count), photoIDs.count == photoURLs.count,
              Set(photoIDs).count == photoIDs.count else { throw RoutineError("Choose one to three diary photos.") }
        let form = try RoutineForm(products: products, notes: notes)
        if let pending = paired.pending, pending.period == period, pending.photoIDs == photoIDs,
           pending.products == form.products, pending.notes == form.notes { return pending }

        let pending = PendingRoutine(id: UUID().uuidString, snapshotID: UUID(), period: period, capturedAt: Date(),
                                     products: form.products, notes: form.notes, photoIDs: photoIDs)
        try save(pending, connection: connection, photoURLs: photoURLs, accountID: accountID)
        return pending
    }

    func submit(accountID: String, connection: RoutineConnection, pending: PendingRoutine) async throws -> RoutineEntry {
        let current = try record(for: accountID)
        guard current.connection == connection, current.snapshotID == pending.snapshotID else {
            throw RoutineError("This saved submission has changed. Open your current diary and try again.")
        }
        let body = try outbox.body(for: pending, accountID: accountID)
        let entry = try await api.upload(pending, body: body, to: connection)
        let latest = try record(for: accountID)
        if latest.connection == connection, latest.snapshotID == pending.snapshotID {
            try write(Record(connection: connection, snapshotID: nil), accountID: accountID)
            outbox.remove(id: pending.snapshotID, accountID: accountID)
        }
        return entry
    }

    private func pairing(_ connection: RoutineConnection, snapshotID: UUID?, accountID: String) throws -> RoutinePairing {
        guard let snapshotID else { return RoutinePairing(connection: connection, pending: nil) }
        do {
            let pending = try outbox.read(id: snapshotID, accountID: accountID)
            return RoutinePairing(connection: connection, pending: pending)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // A Keychain item may survive an uninstall that removed the app's photos.
            // Keep the diary reachable so the user can check whether their upload arrived.
            return RoutinePairing(connection: connection, pending: nil,
                                 recoveryMessage: "The previous upload is no longer on this device. Check recent routines before submitting it again.")
        }
    }

    private func record(for accountID: String) throws -> Record {
        if let saved = try storedRecord(for: accountID) { return saved }
        if let data = try legacy(accountID) {
            let imported = try LegacyRoutinePairing.decode(data)
            if let pending = imported.pending {
                try save(pending, connection: imported.connection, photoURLs: nil, accountID: accountID)
            } else {
                try write(Record(connection: imported.connection, snapshotID: nil), accountID: accountID)
            }
            return Record(connection: imported.connection, snapshotID: imported.pending?.snapshotID)
        }
        return Record(connection: nil, snapshotID: nil)
    }

    private func storedRecord(for accountID: String) throws -> Record? {
        guard let data = try storage.read(account: accountID) else { return nil }
        return try JSONDecoder().decode(Record.self, from: data)
    }

    private func save(_ pending: PendingRoutine, connection: RoutineConnection, photoURLs: [URL]?, accountID: String) throws {
        try outbox.save(pending, photoURLs: photoURLs, accountID: accountID)
        do {
            try write(Record(connection: connection, snapshotID: pending.snapshotID), accountID: accountID)
        } catch {
            outbox.remove(id: pending.snapshotID, accountID: accountID)
            throw error
        }
        outbox.clean(accountID: accountID, keeping: pending.snapshotID)
    }

    private func write(_ record: Record, accountID: String) throws {
        try storage.write(JSONEncoder().encode(record), account: accountID)
    }
}

private struct RoutineForm {
    let products: [RoutineProduct]
    let notes: String

    init(products: [RoutineProduct], notes: String) throws {
        guard products.count <= 20 else { throw RoutineError("Choose up to 20 products.") }
        self.products = try products.map { item in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...150).contains(name.utf16.count) else {
                throw RoutineError("Enter a product name of up to 150 characters, or select No products used.")
            }
            let label = item.ingredients?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard label.utf16.count <= 3000 else { throw RoutineError("Each ingredient label can contain up to 3000 characters.") }
            return RoutineProduct(name: name, ingredients: label.isEmpty ? nil : label)
        }
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard self.notes.utf16.count <= 2000 else { throw RoutineError("Notes can contain up to 2000 characters.") }
    }
}
