import XCTest
@testable import Evoque

final class AccountSessionTests: XCTestCase {
    func testSignOutPreventsLegacyIdentityFromReturning() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = SessionStore(defaults: defaults) { "apple:original" }

        XCTAssertEqual(try session.load(), "apple:original")
        session.save("google:second")
        XCTAssertEqual(try session.load(), "google:second")
        session.save(nil)
        XCTAssertNil(try session.load())
    }

    @MainActor
    func testGoogleCallbackRequiresOriginalStateAndDestination() throws {
        let scheme = "com.googleusercontent.apps.test"
        func code(_ callback: String) throws -> String {
            let url = try XCTUnwrap(URL(string: callback))
            return try GoogleAccountService.authorizationCode(from: url, scheme: scheme, state: "requested")
        }

        let valid = scheme + ":/oauth2callback?state=requested&code=abc"
        XCTAssertEqual(try code(valid), "abc")
        XCTAssertThrowsError(try code(valid + "&code=second"))
        XCTAssertThrowsError(try code(valid.replacingOccurrences(of: "requested", with: "unknown")))
        XCTAssertThrowsError(try code(valid.replacingOccurrences(of: "/oauth2callback", with: "//example.org/oauth2callback")))
        XCTAssertThrowsError(try code(scheme + ":/oauth2callback?state=requested&error=access_denied")) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    #if DEBUG
    @MainActor
    func testDebugLoginRestoresAndSignsOut() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SessionStore(defaults: defaults) { nil }

        let first = SessionViewModel(store: store)
        await first.restore()
        XCTAssertEqual(first.state, .signedOut)
        first.signInForTesting()
        let resumed = SessionViewModel(store: store)
        await resumed.restore()
        XCTAssertEqual(resumed.state, .signedIn("dev:test"))
        resumed.signOut()
        XCTAssertNil(try store.load())
    }
    #endif
}
