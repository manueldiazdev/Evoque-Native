import Foundation

enum RoutinePeriod: String, Codable, CaseIterable {
    case am = "AM"
    case pm = "PM"
}

struct RoutineProduct: Codable, Equatable {
    let name: String
    var ingredients: String? = nil
}

struct RoutineAnalysis: Decodable {
    struct Product: Decodable {
        struct Ingredient: Decodable {
            enum Basis: String, Decodable {
                case providedLabel = "provided_label"
                case possible
            }

            let name: String
            let basis: Basis
        }

        let name: String
        let ingredients: [Ingredient]
        let note: String
    }

    struct Recommendation: Decodable {
        enum Action: String, Decodable {
            case keep, add, remove
            case insufficientEvidence = "insufficient_evidence"
        }

        let action: Action
        let target: String
        let rationale: String
    }

    let summary: String
    let observations: [String]
    let products: [Product]
    let recommendation: Recommendation
    let limitations: [String]
}

struct RoutineEntry: Decodable, Identifiable {
    enum Status: String, Decodable {
        case queued, processing, completed, failed
    }

    let id: String
    let period: RoutinePeriod
    let capturedAt: Date
    let products: [RoutineProduct]
    let notes: String
    let status: Status
    let analysis: RoutineAnalysis?
    let error: String?

    var isValid: Bool {
        !id.isEmpty && (status != .completed || analysis != nil)
    }
}

struct RoutinePairing {
    let connection: RoutineConnection
    let pending: PendingRoutine?
    var recoveryMessage: String? = nil
}

/// The request ID belongs to the server. The snapshot ID locates the immutable
/// multipart file on this installation, even if a diary photo is later deleted.
struct PendingRoutine: Codable, Identifiable {
    let id: String
    let snapshotID: UUID
    let period: RoutinePeriod
    let capturedAt: Date
    let products: [RoutineProduct]
    let notes: String
    let photoIDs: [String]
    var legacyPhotoPaths: [String]? = nil

    var boundary: String { "Evoque-" + snapshotID.uuidString }

    func matches(_ entry: RoutineEntry) -> Bool {
        period == entry.period && products == entry.products && notes == entry.notes &&
        abs(capturedAt.timeIntervalSince(entry.capturedAt)) < 0.001
    }
}

struct RoutineError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum RoutineTimestamp {
    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func parse(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}
