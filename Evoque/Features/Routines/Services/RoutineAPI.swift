import Foundation

struct RoutineAPI {
    private let session: URLSession

    init(session: URLSession? = nil) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        self.session = session ?? URLSession(configuration: configuration)
    }

    func history(_ connection: RoutineConnection) async throws -> [RoutineEntry] {
        struct History: Decodable { let entries: [RoutineEntry] }
        let request = try request(for: connection)
        let response = try await session.data(for: request, delegate: RoutineRedirectPolicy.shared)
        let history: History = try decode(response)
        guard history.entries.allSatisfy(\.isValid) else {
            throw RoutineError("The server returned an invalid routine history.")
        }
        return history.entries
    }

    func upload(_ pending: PendingRoutine, body: URL, to connection: RoutineConnection) async throws -> RoutineEntry {
        var request = try request(for: connection)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("multipart/form-data; boundary=" + pending.boundary, forHTTPHeaderField: "Content-Type")
        let response = try await session.upload(for: request, fromFile: body, delegate: RoutineRedirectPolicy.shared)
        let entry: RoutineEntry = try decode(response)
        guard entry.isValid, pending.matches(entry) else {
            throw RoutineError("The server did not confirm this routine. Retry to check its status.")
        }
        return entry
    }

    private func request(for connection: RoutineConnection) throws -> URLRequest {
        // Revalidate when reading an HTTP pairing saved by a development build.
        let verified = try RoutineConnection(serverURL: connection.baseURL.absoluteString, token: connection.token)
        var request = URLRequest(url: verified.baseURL.appendingPathComponent("api/routines"))
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer " + verified.token, forHTTPHeaderField: "Authorization")
        return request
    }

    private func decode<T: Decodable>(_ response: (Data, URLResponse)) throws -> T {
        let (data, response) = response
        guard let http = response as? HTTPURLResponse else {
            throw RoutineError("The routine server did not return an HTTP response.")
        }
        guard (200...299).contains(http.statusCode) else {
            let message = try? JSONDecoder().decode(ServerError.self, from: data).error
            throw RoutineError(message ?? "The routine server returned HTTP \(http.statusCode).")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let string = try decoder.singleValueContainer().decode(String.self)
            guard let date = RoutineTimestamp.parse(string) else { throw RoutineError("Invalid routine timestamp.") }
            return date
        }
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw RoutineError("The server returned an unreadable routine response. Check the server URL.")
        }
    }

    private struct ServerError: Decodable { let error: String }
}

/// A redirected POST could send face photos to a different host. Only the
/// exact, user-paired endpoint is allowed to receive a diary request.
private final class RoutineRedirectPolicy: NSObject, URLSessionTaskDelegate {
    static let shared = RoutineRedirectPolicy()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
