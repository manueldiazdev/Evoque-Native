import os
import XCTest
@testable import Evoque

final class RoutineServiceTests: XCTestCase {
    private let account = "apple:fixture"
    private let server = "https://diary.example"
    private let token = "evq_test"
    private var directory: URL!
    private var outbox: RoutineOutbox!
    private var storage: MemoryPairings!
    private var api: RoutineAPI!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        outbox = RoutineOutbox(directory: directory.appendingPathComponent("outbox"), documents: directory)
        storage = MemoryPairings()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RoutineTestProtocol.self]
        api = RoutineAPI(session: URLSession(configuration: config))
        RoutineTestProtocol.respond = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/routines")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer evq_test")
            return (200, Data(#"{"entries":[]}"#.utf8))
        }
    }

    override func tearDownWithError() throws {
        RoutineTestProtocol.respond = nil
        try FileManager.default.removeItem(at: directory)
    }

    func testLostResponseAndRestartKeepExactRequestAndPhotoBytesUntilAcknowledgement() async throws {
        let service = RoutineService(storage: storage, outbox: outbox, api: api)
        let pairing = try await service.pair(accountID: account, serverURL: server, token: token).pairing
        let photo = directory.appendingPathComponent("photo.png")
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a2ioAAAAASUVORK5CYII="))
        try png.write(to: photo)
        let pending = try await service.prepare(accountID: account, connection: pairing.connection,
                                                period: .pm, products: [], notes: " Evening ",
                                                photoIDs: ["first"], photoURLs: [photo])
        let bodyURL = try outbox.body(for: pending, accountID: account)
        let originalBody = try Data(contentsOf: bodyURL)
        XCTAssertTrue(originalBody.range(of: Data("filename=\"face-1.jpg\"".utf8)) != nil)
        XCTAssertTrue(originalBody.range(of: Data([0xff, 0xd8, 0xff])) != nil)

        RoutineTestProtocol.respond = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "multipart/form-data; boundary=" + pending.boundary)
            throw URLError(.networkConnectionLost)
        }
        do {
            _ = try await service.submit(accountID: account, connection: pairing.connection, pending: pending)
            XCTFail("Expected the lost response to be reported")
        } catch { XCTAssertEqual((error as NSError).code, URLError.networkConnectionLost.rawValue) }

        try FileManager.default.removeItem(at: photo)
        let reopened = RoutineService(storage: storage, outbox: outbox, api: api)
        let saved = try await reopened.load(accountID: account)
        let retry = try XCTUnwrap(saved?.pending)
        XCTAssertEqual(retry.id, pending.id)
        XCTAssertEqual(retry.snapshotID, pending.snapshotID)
        XCTAssertEqual(retry.capturedAt, pending.capturedAt)
        let retryURL = try outbox.body(for: retry, accountID: account)
        XCTAssertEqual(try Data(contentsOf: retryURL), originalBody)
        let otherAccount = try await reopened.load(accountID: "google:other")
        XCTAssertNil(otherAccount)

        RoutineTestProtocol.respond = { _ in (200, Data(#"{"id":"unrelated"}"#.utf8)) }
        do {
            _ = try await reopened.submit(accountID: account, connection: pairing.connection, pending: retry)
            XCTFail("Malformed acknowledgements must keep the pending upload")
        } catch {
            let saved = try await reopened.load(accountID: account)
            XCTAssertEqual(saved?.pending?.id, pending.id)
        }

        let reply: [String: Any] = ["id": "server-entry", "period": "PM", "products": [], "notes": "Evening",
                                    "capturedAt": RoutineTimestamp.format(pending.capturedAt), "status": "queued",
                                    "analysis": NSNull(), "error": NSNull()]
        let acknowledgement = try JSONSerialization.data(withJSONObject: reply)
        RoutineTestProtocol.respond = { _ in (200, acknowledgement) }
        let entry = try await reopened.submit(accountID: account, connection: pairing.connection, pending: retry)
        XCTAssertEqual(entry.id, "server-entry")
        let acknowledged = try await reopened.load(accountID: account)
        XCTAssertNil(acknowledged?.pending)
        XCTAssertFalse(FileManager.default.fileExists(atPath: bodyURL.path))
    }

    @MainActor
    func testLegacyPendingUsesOriginalPhotoAndIsNotReimportedAfterDisconnect() async throws {
        let legacyJSON = Data(#"""
        {"connection":{"baseUrl":"https://diary.example","token":"evq_old"},
         "pending":{"photoIds":["diary-1"],"submission":{"clientRequestId":"old-request-123",
         "period":"AM","capturedAt":"2026-12-09T12:10:00.000Z","products":[{"name":"Cleanser"}],
         "photoPaths":["/old/ios/container/Documents/photo_123.jpg"]}}}
        """#.utf8)
        let bytes = Data([0xff, 0xd8, 0xff, 0xe0, 0x01, 0x02, 0x03])
        try bytes.write(to: directory.appendingPathComponent("photo_123.jpg"))
        let service = RoutineService(storage: storage, outbox: outbox, api: api, legacy: { _ in legacyJSON })
        let pairing = try await service.load(accountID: account)
        let pending = try XCTUnwrap(pairing?.pending)
        XCTAssertEqual(pending.id, "old-request-123")
        let body = try Data(contentsOf: outbox.body(for: pending, accountID: account))
        XCTAssertNotNil(body.range(of: bytes))
        outbox.remove(id: pending.snapshotID, accountID: account)
        let afterReinstall = try await service.load(accountID: account)
        XCTAssertEqual(afterReinstall?.connection, pairing?.connection)
        XCTAssertNotNil(afterReinstall?.recoveryMessage)
        let screen = RoutineViewModel(accountID: account, service: service)
        await screen.restore()
        XCTAssertEqual(screen.error, afterReinstall?.recoveryMessage)
        XCTAssertFalse(screen.editingServer)
        try await service.disconnect(accountID: account)
        let afterDisconnect = try await service.load(accountID: account)
        XCTAssertNil(afterDisconnect)
    }

    func testPairOnlyPersistsAfterDiaryValidation() async throws {
        let service = RoutineService(storage: storage, outbox: outbox, api: api)
        for (status, response) in [(401, #"{"error":"Invalid diary token."}"#), (200, #"{"entries":[{}]}"#)] {
            RoutineTestProtocol.respond = { _ in (status, Data(response.utf8)) }
            do {
                _ = try await service.pair(accountID: account, serverURL: server, token: token)
                XCTFail("An unverified server was saved")
            } catch {
                let loaded = try await service.load(accountID: account)
                XCTAssertNil(loaded)
            }
        }
    }

    func testOriginsAndTokensAreValidatedBeforeUse() throws {
        let good = try RoutineConnection(serverURL: " HTTPS://DIARY.EXAMPLE:443/// ", token: " evq_ok ")
        XCTAssertEqual(good.baseURL.absoluteString, "https://diary.example:443")
        XCTAssertEqual(good.token, "evq_ok")
        for url in ["https://user@host.example", "https://host.example?q=1", "https://host.example/api",
                    "https://host.example:65536", "http://1.2.3.4", "http://127.0.0.999", "http://0177.0.0.1"] {
            XCTAssertThrowsError(try RoutineConnection(serverURL: url, token: token), url)
        }
        XCTAssertThrowsError(try RoutineConnection(serverURL: server, token: "sk-test"))
        XCTAssertThrowsError(try RoutineConnection(serverURL: server, token: "two words"))
        #if DEBUG
        for local in ["127.0.0.1", "[::1]", "192.168.1.30", "172.31.0.12", "mac.local"] {
            XCTAssertNoThrow(try RoutineConnection(serverURL: "http://\(local):4000", token: token))
        }
        #endif
    }
}

private final class MemoryPairings: RoutinePairingStorage, Sendable {
    private let records = OSAllocatedUnfairLock(initialState: [String: Data]())

    func read(account: String) throws -> Data? {
        records.withLock { $0[account] }
    }

    func write(_ value: Data, account: String) throws {
        records.withLock { $0[account] = value }
    }
}

private final class RoutineTestProtocol: URLProtocol {
    typealias Responder = @Sendable (URLRequest) throws -> (Int, Data)
    private static let handler = OSAllocatedUnfairLock<Responder?>(initialState: nil)
    static var respond: Responder? {
        get { handler.withLock { $0 } }
        set { handler.withLock { $0 = newValue } }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            guard let respond = Self.respond, let url = request.url else { throw URLError(.badURL) }
            let (status, data) = try respond(request)
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                           headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
