import Foundation
import XCTest
@testable import Evoque

final class DiaryStoreTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var documents: URL { root.appendingPathComponent("Documents") }
    private var support: URL { root.appendingPathComponent("Support") }
    private var store: DiaryStore { DiaryStore(documents: documents, support: support) }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
    }

    func testConcurrentCapturesKeepTheirOwnerAfterRelaunch() async throws {
        let writer = store
        let first = Data([1, 2])
        let second = Data([3, 4])
        async let firstCapture = writer.savePhoto(first, for: "google:42")
        async let secondCapture = writer.savePhoto(second, for: "apple:42")
        let (googlePhoto, applePhoto) = try await (firstCapture, secondCapture)
        try await writer.toggleBlur(for: "apple:42")

        let reader = store
        let googleEntries = try await reader.entries(for: "google:42")
        let appleEntries = try await reader.entries(for: "apple:42")
        XCTAssertEqual(googleEntries, [googlePhoto])
        XCTAssertEqual(appleEntries.map(\.id), [applePhoto.id])
        XCTAssertTrue(try XCTUnwrap(appleEntries.first).isBlurred)
        XCTAssertEqual(try Data(contentsOf: documents.appendingPathComponent(googlePhoto.photoPath)), first)
        XCTAssertEqual(try Data(contentsOf: documents.appendingPathComponent(applePhoto.photoPath)), second)
    }

    func testLegacyEntriesResolveAfterContainerMoveAndKeepTheirOwners() throws {
        let json = #"""
        {"entries":[
          {"id":"old","date":"2025-12-12T08:00:00.008Z","selfiePhotoPath":"file:///old/Documents/photo_42.jpg"},
          {"ownerId":"apple:42","id":"recent","date":"2026-12-09T08:00:00Z","selfiePhotoPath":"/old/Documents/diary-photos/photo_abc-D.jpg","isBlurred":true}
        ]}
        """#
        let entries = try LegacyDiary.entries(from: Data(json.utf8))
        XCTAssertEqual(entries.map(\.ownerID), ["dev:test", "apple:42"])
        XCTAssertEqual(entries.map(\.photoPath), ["photo_42.jpg", "diary-photos/photo_abc-D.jpg"])
        XCTAssertEqual(entries.last?.photoURL, URL.documentsDirectory.appendingPathComponent("diary-photos/photo_abc-D.jpg"))
        XCTAssertTrue(try XCTUnwrap(entries.last).isBlurred)
    }

    func testUnreadableIndexSurvivesFailedCapture() async throws {
        let index = support.appendingPathComponent("Evoque/diary.json")
        try FileManager.default.createDirectory(at: index.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let corrupted = Data("unexpected contents".utf8)
        try corrupted.write(to: index)
        do {
            _ = try await store.savePhoto(Data([1]), for: "apple:42")
            XCTFail("A corrupt diary must be reported before writing a new photo")
        } catch {
            XCTAssertEqual(try Data(contentsOf: index), corrupted)
            XCTAssertFalse(FileManager.default.fileExists(atPath: documents.path))
        }
    }
}
