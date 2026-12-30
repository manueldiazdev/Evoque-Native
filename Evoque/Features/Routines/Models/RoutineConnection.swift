import Foundation

struct RoutineConnection: Codable, Equatable {
    let baseURL: URL
    let token: String

    static var defaultServerURL: String {
        #if DEBUG
        return "http://127.0.0.1:4000"
        #else
        return ""
        #endif
    }

    init(serverURL: String, token: String) throws {
        let origin = serverURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pattern = #"^https?://(?:\[[0-9a-f:]+\]|[a-z0-9.-]+)(?::[0-9]{1,5})?/*$"#
        guard origin.range(of: pattern, options: .regularExpression) != nil,
              var parts = URLComponents(string: origin),
              let host = parts.host, !host.isEmpty,
              parts.port.map({ (1...65535).contains($0) }) ?? true else {
            throw RoutineError("Enter the server address, including https:// and its port if needed.")
        }
        if parts.scheme == "http" {
            #if DEBUG
            let allowed = Self.isLocal(host)
            #else
            let allowed = false
            #endif
            guard allowed else {
                throw RoutineError("Use HTTPS. Local network HTTP is available in development builds.")
            }
        }
        parts.path = ""
        guard let baseURL = parts.url else { throw RoutineError("Enter a valid server URL.") }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.range(of: #"^[A-Za-z0-9._~-]{1,512}$"#, options: .regularExpression) != nil,
              !token.lowercased().hasPrefix("sk-") else {
            throw RoutineError("Enter the diary pairing token printed by the Evoque server.")
        }
        self.baseURL = baseURL
        self.token = token
    }

    private static func isLocal(_ host: String) -> Bool {
        if ["localhost", "::1", "[::1]"].contains(host) || host.hasSuffix(".local") { return true }
        let parts = host.components(separatedBy: ".")
        let octets = parts.compactMap(UInt8.init)
        guard octets.count == 4, parts == octets.map({ String($0) }) else { return false }
        return octets[0] == 127 || octets[0] == 10 ||
            (octets[0] == 192 && octets[1] == 168) ||
            (octets[0] == 172 && (16...31).contains(octets[1]))
    }
}
