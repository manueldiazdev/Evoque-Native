import Foundation
import XCTest
@testable import Evoque

final class LegacyEvoqueStoreTests: XCTestCase {
    // Produced by the MMKV 2.0.0 core bundled in the original app. Only the
    // committed bytes and metadata are included; mmap page padding is omitted.
    private let fixtures = [
        "mmkv.default": "WgAAAJqF1HEMcGVyc2lzdDpyb290SEd7ImF1dGgiOiJ7XCJhY2NvdW50SWRcIjpcImFwcGxlOmV4YW1wbGVcIn0iLCJkaWFyeSI6IntcImVudHJpZXNcIjpbXX0ifQ==",
        "mmkv.default.crc": "o7KFRgQAAAABAAAAAAAAAAAAAAAAAAAAAAAAAFoAAAAEAAAABkYR1g==",
        "evoque.routinePairings": "TQAAAJqF1HEOZ29vZ2xlOnJlbW92ZWQIB3JlbW92ZWQNYXBwbGU6ZXhhbXBsZRIReyJjb25uZWN0aW9uIjp7fX0OZ29vZ2xlOnJlbW92ZWQA",
        "evoque.routinePairings.crc": "mJFi6AQAAAABAAAAAAAAAAAAAAAAAAAAAAAAAE0AAAAEAAAABkYR1g==",
    ]
    private let documents = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var mmkv: URL { documents.appendingPathComponent("mmkv") }
    private var store: LegacyEvoqueStore { LegacyEvoqueStore(documentsDirectory: documents) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: mmkv, withIntermediateDirectories: true)
        for (filename, encoded) in fixtures {
            let data = try XCTUnwrap(Data(base64Encoded: encoded))
            try data.write(to: mmkv.appendingPathComponent(filename))
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: documents)
    }

    func testReadsNestedReduxSlices() throws {
        XCTAssertEqual(try store.accountID(), "apple:example")
        XCTAssertEqual(try store.reduxSlice(named: "diary"), Data(#"{"entries":[]}"#.utf8))
        XCTAssertNil(try store.reduxSlice(named: "missing"))
    }

    func testReadsOnlyCurrentPairings() throws {
        XCTAssertEqual(try store.routinePairing(accountID: "apple:example"), Data(#"{"connection":{}}"#.utf8))
        XCTAssertNil(try store.routinePairing(accountID: "google:removed"))
        XCTAssertNil(try store.routinePairing(accountID: "google:other"))
    }

    func testRejectsCorruptionBeforeRestoringAnAccount() throws {
        let file = mmkv.appendingPathComponent("mmkv.default")
        var bytes = try Data(contentsOf: file)
        bytes[bytes.count - 1] ^= 1
        try bytes.write(to: file)
        XCTAssertThrowsError(try store.accountID())
    }

    func testMissingStoreMeansFreshInstall() throws {
        try FileManager.default.removeItem(at: mmkv)
        XCTAssertNil(try store.accountID())
        XCTAssertNil(try store.routinePairing(accountID: "apple:example"))
    }
}
