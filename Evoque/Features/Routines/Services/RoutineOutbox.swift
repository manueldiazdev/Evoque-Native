import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Keeps one durable multipart body per unconfirmed submission. The app can
/// retry with the same bytes after a restart or a change to the diary photo.
struct RoutineOutbox: Sendable {
    let directory: URL
    let documents: URL
    private var files: FileManager { .default }

    func save(_ pending: PendingRoutine, photoURLs: [URL]?, accountID: String) throws {
        var folder = folder(for: pending.snapshotID, accountID: accountID)
        try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        do {
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            if let photoURLs {
                try writeBody(for: pending, in: folder, photoCount: photoURLs.count) { index in
                    try Self.jpeg(from: photoURLs[index])
                }
            }
            try JSONEncoder().encode(pending).write(to: folder.appendingPathComponent("entry.json"), options: .atomic)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    func read(id: UUID, accountID: String) throws -> PendingRoutine {
        let file = folder(for: id, accountID: accountID).appendingPathComponent("entry.json")
        let pending = try JSONDecoder().decode(PendingRoutine.self, from: Data(contentsOf: file))
        guard pending.snapshotID == id else { throw RoutineError("The saved routine could not be read.") }
        return pending
    }

    func body(for pending: PendingRoutine, accountID: String) throws -> URL {
        let folder = folder(for: pending.snapshotID, accountID: accountID)
        let url = folder.appendingPathComponent("upload.multipart")
        if !files.fileExists(atPath: url.path) {
            // Old builds saved the original paths. Reuse their exact JPEG (or
            // the cached HEIC conversion) when retrying an imported submission.
            guard let paths = pending.legacyPhotoPaths else {
                throw RoutineError("The saved upload is missing. Check the diary history before submitting another entry.")
            }
            try writeBody(for: pending, in: folder, photoCount: paths.count) { index in
                try legacyJPEG(at: paths[index])
            }
        }
        return url
    }

    func remove(id: UUID?, accountID: String) {
        guard let id else { return }
        try? files.removeItem(at: folder(for: id, accountID: accountID))
    }

    func clean(accountID: String, keeping snapshotID: UUID?) {
        let directory = accountDirectory(accountID)
        let contents = (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for folder in contents {
            guard let id = UUID(uuidString: folder.lastPathComponent), id != snapshotID else { continue }
            try? files.removeItem(at: folder)
        }
    }

    private func accountDirectory(_ accountID: String) -> URL {
        let name = Self.hexDigest(Data(accountID.utf8))
        return directory.appendingPathComponent(name, isDirectory: true)
    }

    private func folder(for id: UUID, accountID: String) -> URL {
        accountDirectory(accountID).appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private static func hexDigest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func writeBody(for pending: PendingRoutine, in folder: URL, photoCount: Int,
                           photo: (Int) throws -> Data) throws {
        let temporary = folder.appendingPathComponent("upload.partial")
        let target = folder.appendingPathComponent("upload.multipart")
        try Data().write(to: temporary, options: .completeFileProtection)
        defer { try? files.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }

        func line(_ string: String) throws {
            try handle.write(contentsOf: Data((string + "\r\n").utf8))
        }
        func startPart(_ name: String) throws {
            try line("--" + pending.boundary)
            try line("Content-Disposition: form-data; name=\"" + name + "\"")
            try line("")
        }
        func field(_ name: String, value: String) throws {
            try startPart(name)
            try line(value)
        }

        try field("clientRequestId", value: pending.id)
        try field("period", value: pending.period.rawValue)
        try field("capturedAt", value: RoutineTimestamp.format(pending.capturedAt))
        let products = try JSONEncoder().encode(pending.products)
        try field("products", value: String(decoding: products, as: UTF8.self))
        if !pending.notes.isEmpty { try field("notes", value: pending.notes) }
        for index in 0..<photoCount {
            try line("--" + pending.boundary)
            try line("Content-Disposition: form-data; name=\"photos\"; filename=\"face-\(index + 1).jpg\"")
            try line("Content-Type: image/jpeg")
            try line("")
            try handle.write(contentsOf: photo(index))
            try line("")
        }
        try line("--" + pending.boundary + "--")
        try handle.synchronize()
        try files.moveItem(at: temporary, to: target)
    }

    private static func jpeg(from url: URL) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw RoutineError("A selected diary photo could not be opened. Choose another photo.")
        }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw RoutineError("Unable to prepare the selected photo.")
        }
        CGImageDestinationAddImage(output, image, [kCGImageDestinationLossyCompressionQuality: 0.90] as CFDictionary)
        guard CGImageDestinationFinalize(output), data.length <= 8 * 1024 * 1024 else {
            throw RoutineError("A selected photo could not be converted for upload.")
        }
        return data as Data
    }

    private func legacyJPEG(at storedPath: String) throws -> Data {
        // Resolve only the two file layouts the React Native diary wrote, even
        // when the saved absolute URL contains an obsolete iOS container UUID.
        let pattern = #"(?:^|/Documents/)(diary-photos/photo_[A-Za-z0-9_-]+\.jpg|photo_[0-9]+\.jpg)$"#
        guard let match = storedPath.range(of: pattern, options: .regularExpression) else {
            throw RoutineError("The photo from your previous Evoque upload is unavailable.")
        }
        let relative = String(storedPath[match]).replacingOccurrences(of: "/Documents/", with: "")
        let original = documents.appendingPathComponent(relative)
        guard let data = try? Data(contentsOf: original, options: .mappedIfSafe) else {
            throw RoutineError("A photo from your previous Evoque upload is missing. Check recent routines before starting a new upload.")
        }
        if data.count <= 8 * 1024 * 1024, data.starts(with: [0xff, 0xd8, 0xff]) { return data }
        let converted = documents.appendingPathComponent("routine-uploads/" + Self.hexDigest(data) + ".jpg")
        if files.fileExists(atPath: converted.path) { return try Data(contentsOf: converted) }
        return try Self.jpeg(from: original)
    }
}
