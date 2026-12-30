import CryptoKit
import Foundation
import UIKit

enum GoogleSignInError: LocalizedError {
    case configuration, unavailable, invalidResponse, denied, expired

    var errorDescription: String? {
        switch self {
        case .configuration: return "Google Sign-In is missing its iOS client ID."
        case .unavailable: return "Could not open Google Sign-In. Please try again."
        case .invalidResponse: return "Could not verify the response from Google. Please sign in again."
        case .denied: return "Google did not authorize this sign-in."
        case .expired: return "Your Google session expired. Please sign in again."
        }
    }
}

/// The saved identity is Google's stable OpenID subject, matching the former client's google:<id>.
@MainActor
struct GoogleAccountService {
    private let keychain = KeychainStore(service: "com.vinoandvine.evoque.google")
    private let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String
    private static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!
    private static let userInfoURL = URL(string: "https://openidconnect.googleapis.com/v1/userinfo")!

    func signIn(anchor: UIWindow) async throws -> String {
        guard let clientID, !clientID.isEmpty else { throw GoogleSignInError.configuration }
        let scheme = clientID.components(separatedBy: ".").reversed().joined(separator: ".")
        let callback = scheme + ":/oauth2callback"
        let verifier = Self.randomToken()
        let state = Self.randomToken()
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        var request = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        request.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: callback),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: "openid email profile"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "select_account consent")
        ]
        guard let url = request.url else { throw GoogleSignInError.configuration }
        let result = try await GoogleAuthorizationBrowser(anchor: anchor).open(url, callbackScheme: scheme)
        let code = try Self.authorizationCode(from: result, scheme: scheme, state: state)
        let tokens = try await exchange([
            "grant_type": "authorization_code", "code": code,
            "client_id": clientID, "redirect_uri": callback, "code_verifier": verifier
        ])
        let accountID = try await accountID(for: tokens.accessToken)
        guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else {
            throw GoogleSignInError.invalidResponse
        }
        try keychain.write(Data(refreshToken.utf8), account: accountID)
        return accountID
    }

    func canRestore(_ savedAccount: String) async throws -> Bool {
        guard let clientID, !clientID.isEmpty else { throw GoogleSignInError.configuration }
        guard let data = try keychain.read(account: savedAccount),
              let refreshToken = String(data: data, encoding: .utf8) else { return false }
        let tokens = try await exchange([
            "grant_type": "refresh_token", "refresh_token": refreshToken, "client_id": clientID
        ])
        guard try await accountID(for: tokens.accessToken) == savedAccount else { return false }
        if let rotated = tokens.refreshToken {
            try keychain.write(Data(rotated.utf8), account: savedAccount)
        }
        return true
    }

    func signOut(account: String) throws {
        try keychain.remove(account: account)
    }

    private func accountID(for accessToken: String) async throws -> String {
        var request = URLRequest(url: Self.userInfoURL)
        request.setValue("Bearer " + accessToken, forHTTPHeaderField: "Authorization")
        let data = try await send(request)
        let user = try JSONDecoder().decode(GoogleUser.self, from: data)
        guard !user.sub.isEmpty else { throw GoogleSignInError.invalidResponse }
        return "google:" + user.sub
    }

    static func authorizationCode(from url: URL, scheme: String, state: String) throws -> String {
        guard let response = URLComponents(url: url, resolvingAgainstBaseURL: false),
              response.scheme == scheme, response.host == nil, response.path == "/oauth2callback",
              let items = response.queryItems else { throw GoogleSignInError.invalidResponse }
        func values(_ name: String) -> [String] {
            items.filter { $0.name == name }.compactMap(\.value)
        }
        guard values("state") == [state] else { throw GoogleSignInError.invalidResponse }
        if values("error") == ["access_denied"] { throw CancellationError() }
        guard values("error").isEmpty else { throw GoogleSignInError.denied }
        let codes = values("code")
        guard codes.count == 1, let code = codes.first, !code.isEmpty else { throw GoogleSignInError.invalidResponse }
        return code
    }

    private func exchange(_ parameters: [String: String]) async throws -> Tokens {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        return try await JSONDecoder().decode(Tokens.self, from: send(request))
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw GoogleSignInError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 401 ||
                (try? JSONDecoder().decode(OAuthError.self, from: data))?.error == "invalid_grant" {
                throw GoogleSignInError.expired
            }
            throw GoogleSignInError.unavailable
        }
        return data
    }

    private static func randomToken() -> String {
        base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    private struct GoogleUser: Decodable { let sub: String }
    private struct OAuthError: Decodable { let error: String }
    private struct Tokens: Decodable {
        let accessToken: String
        let refreshToken: String?
        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
        }
    }
}
