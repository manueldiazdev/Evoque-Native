import AuthenticationServices
import Combine
import UIKit

@MainActor
final class SessionViewModel: ObservableObject {
    enum State: Equatable {
        case restoring
        case signedOut
        case signedIn(String)
    }

    @Published private(set) var state = State.restoring
    @Published private(set) var isSigningIn = false
    @Published var errorMessage: String?

    private let store: SessionStore
    private let google = GoogleAccountService()
    private let apple = ASAuthorizationAppleIDProvider()
    private var revocationObserver: AnyCancellable?
    private var restoreStarted = false

    init(store: SessionStore = SessionStore()) {
        self.store = store
        revocationObserver = NotificationCenter.default
            .publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, case let .signedIn(id) = self.state, id.hasPrefix("apple:") else { return }
                self.signOut()
            }
    }

    func restore() async {
        guard !restoreStarted else { return }
        restoreStarted = true
        do {
            guard let id = try store.load() else {
                state = .signedOut
                return
            }
            let authorized: Bool
            if id.hasPrefix("apple:"), id.count > "apple:".count {
                let user = String(id.dropFirst("apple:".count))
                authorized = try await apple.credentialState(forUserID: user) == .authorized
            } else if id.hasPrefix("google:"), id.count > "google:".count {
                authorized = try await google.canRestore(id)
            } else {
                #if DEBUG
                authorized = id == "dev:test"
                #else
                authorized = false
                #endif
            }
            if authorized {
                state = .signedIn(id)
            } else {
                store.save(nil)
                state = .signedOut
            }
        } catch {
            // Keep the account hint after network failures so a later launch can retry provider verification.
            state = .signedOut
            errorMessage = "Could not restore your session. Please sign in again."
        }
    }

    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        isSigningIn = true
        request.requestedScopes = [.fullName, .email]
    }

    func finishAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        defer { isSigningIn = false }
        do {
            let authorization = try result.get()
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  !credential.user.isEmpty,
                  try await apple.credentialState(forUserID: credential.user) == .authorized else {
                errorMessage = "Apple could not verify this account. Please try again."
                return
            }
            open("apple:" + credential.user)
        } catch let error as ASAuthorizationError where error.code == .canceled {
            return
        } catch {
            errorMessage = "Could not sign in with Apple. Please try again."
        }
    }

    func signInWithGoogle(anchor: UIWindow?) async {
        guard !isSigningIn else { return }
        guard let anchor else {
            errorMessage = GoogleSignInError.unavailable.localizedDescription
            return
        }
        isSigningIn = true
        defer { isSigningIn = false }
        do {
            let id = try await google.signIn(anchor: anchor)
            open(id)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if DEBUG
    func signInForTesting() {
        guard !isSigningIn else { return }
        open("dev:test")
    }
    #endif

    func signOut() {
        if case let .signedIn(id) = state, id.hasPrefix("google:") {
            do {
                try google.signOut(account: id)
            } catch {
                errorMessage = "Signed out of Evoque. Could not remove the Google session from Keychain."
            }
        }
        store.save(nil)
        state = .signedOut
    }

    private func open(_ id: String) {
        store.save(id)
        state = .signedIn(id)
    }
}
