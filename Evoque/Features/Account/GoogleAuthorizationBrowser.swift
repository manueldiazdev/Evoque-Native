import AuthenticationServices
import UIKit

/// Presents Google's consent screen in the system browser. iOS delivers its callback directly to this session.
@MainActor
final class GoogleAuthorizationBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    private let anchor: UIWindow
    private var session: ASWebAuthenticationSession?
    private var pending: CheckedContinuation<URL, Error>?

    init(anchor: UIWindow) {
        self.anchor = anchor
    }

    func open(_ url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            let browser = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { url, error in
                Task { @MainActor in self.finish(url: url, error: error) }
            }
            session = browser
            browser.presentationContextProvider = self
            if !browser.start() {
                finish(url: nil, error: GoogleSignInError.unavailable)
            }
        }
    }

    private func finish(url: URL?, error: Error?) {
        guard let continuation = pending else { return }
        pending = nil
        session = nil
        if let url {
            continuation.resume(returning: url)
        } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
            continuation.resume(throwing: CancellationError())
        } else {
            continuation.resume(throwing: error ?? GoogleSignInError.unavailable)
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { anchor }
}
