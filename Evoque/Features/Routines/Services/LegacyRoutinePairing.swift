import Foundation

enum LegacyRoutinePairing {
    private struct Record: Decodable {
        struct Connection: Decodable {
            let baseUrl: String
            let token: String
        }

        struct Pending: Decodable {
            struct Submission: Decodable {
                let clientRequestId: String
                let capturedAt: String
                let period: RoutinePeriod
                let products: [RoutineProduct]
                let notes: String?
                let photoPaths: [String]
            }

            let submission: Submission
            let photoIds: [String]
        }

        let connection: Connection
        let pending: Pending?
    }

    static func decode(_ data: Data) throws -> RoutinePairing {
        let saved = try JSONDecoder().decode(Record.self, from: data)
        let connection = try RoutineConnection(serverURL: saved.connection.baseUrl, token: saved.connection.token)
        let pending = try saved.pending.map { item in
            let submission = item.submission
            guard let capturedAt = RoutineTimestamp.parse(submission.capturedAt),
                  (1...3).contains(item.photoIds.count), submission.photoPaths.count == item.photoIds.count,
                  submission.clientRequestId.range(of: #"^[A-Za-z0-9._-]{8,100}$"#, options: .regularExpression) != nil else {
                throw RoutineError("Unable to read the pending submission from the previous version of Evoque.")
            }
            return PendingRoutine(id: submission.clientRequestId, snapshotID: UUID(), period: submission.period,
                                  capturedAt: capturedAt, products: submission.products, notes: submission.notes ?? "",
                                  photoIDs: item.photoIds, legacyPhotoPaths: submission.photoPaths)
        }
        return RoutinePairing(connection: connection, pending: pending)
    }
}
