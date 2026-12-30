import Foundation
import zlib

/// Read-only access to the two unencrypted MMKV files written by the React Native client.
/// Each feature owns the conversion of its JSON into native storage.
struct LegacyEvoqueStore {
    private let directory: URL

    init(documentsDirectory: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        directory = documentsDirectory.appendingPathComponent("mmkv", isDirectory: true)
    }

    func accountID() throws -> String? {
        struct Auth: Decodable {
            var accountId: String?
        }

        guard let slice = try reduxSlice(named: "auth") else { return nil }
        return try JSONDecoder().decode(Auth.self, from: slice).accountId
    }

    func reduxSlice(named name: String) throws -> Data? {
        guard let root = try value(for: "persist:root", in: "mmkv.default") else { return nil }
        // redux-persist serializes each slice into a string before encoding its root object.
        let slices = try JSONDecoder().decode([String: String].self, from: root)
        return slices[name].map { Data($0.utf8) }
    }

    func routinePairing(accountID: String) throws -> Data? {
        try value(for: accountID, in: "evoque.routinePairings")
    }

    private func value(for key: String, in file: String) throws -> Data? {
        let fileURL = directory.appendingPathComponent(file)
        let data: Data
        do {
            data = try Data(contentsOf: fileURL, options: .mappedIfSafe)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return nil
        }
        let metadata = try Data(contentsOf: fileURL.appendingPathExtension("crc"), options: .mappedIfSafe)
        let version = try metadata.littleEndianUInt32(at: 4)
        // From v3 onward the sidecar holds the authoritative committed byte count.
        let size = try Int(version >= 3 ? metadata.littleEndianUInt32(at: 28) : data.littleEndianUInt32(at: 0))
        guard data.count >= 4, size <= data.count - 4 else { throw LegacyReadError.invalidData }
        let payload = data[4..<(4 + size)]
        let digest = payload.withUnsafeBytes { bytes in
            crc32(0, bytes.bindMemory(to: UInt8.self).baseAddress, UInt32(size))
        }
        guard try UInt32(digest) == metadata.littleEndianUInt32(at: 0) else { throw LegacyReadError.invalidData }
        guard !payload.isEmpty else { return nil }

        var records = LegacyCursor(bytes: payload)
        _ = try records.readLength() // MMKV's leading dictionary size placeholder.
        var latest: Data?
        while !records.isAtEnd {
            let storedKey = try records.readField()
            guard !storedKey.isEmpty else { continue }
            let field = try records.readField()
            if storedKey.elementsEqual(key.utf8) {
                // MMKV appends updates and represents deletion with a zero-length field.
                latest = field.isEmpty ? nil : field
            }
        }
        guard let latest else { return nil }
        var string = LegacyCursor(bytes: latest)
        let utf8 = try string.readField()
        guard string.isAtEnd else { throw LegacyReadError.invalidData }
        return Data(utf8)
    }
}

private enum LegacyReadError: LocalizedError {
    case invalidData

    var errorDescription: String? {
        "Evoque couldn’t read the data from the previous installation."
    }
}

private extension Data {
    func littleEndianUInt32(at offset: Int) throws -> UInt32 {
        guard offset >= startIndex, endIndex - offset >= 4 else { throw LegacyReadError.invalidData }
        return self[offset..<(offset + 4)].withUnsafeBytes {
            UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))
        }
    }
}

/// MMKV frames its keys, values, and UTF-8 strings with Protobuf varint lengths.
private struct LegacyCursor {
    let bytes: Data
    var position: Int

    init(bytes: Data) {
        self.bytes = bytes
        position = bytes.startIndex
    }

    var isAtEnd: Bool { position == bytes.endIndex }

    mutating func readField() throws -> Data {
        let length = try readLength()
        guard length <= bytes.endIndex - position else { throw LegacyReadError.invalidData }
        let start = position
        position += length
        return bytes[start..<position]
    }

    mutating func readLength() throws -> Int {
        var value = 0
        for shift in stride(from: 0, through: 28, by: 7) {
            guard !isAtEnd else { throw LegacyReadError.invalidData }
            let byte = bytes[position]
            position += 1
            guard shift < 28 || byte <= 0x0f else { throw LegacyReadError.invalidData }
            value |= Int(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return value }
        }
        throw LegacyReadError.invalidData
    }
}
