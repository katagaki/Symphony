import Foundation

struct ProviderClient {
    let base: String
    let token: String
    var session: URLSession = .shared
    var github: GitHubSession? = nil
    var playAccount: PlayAccount? = nil

    func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let github else { return try await send(path, method: method, body: body, token: token) }
        let current = try await github.token()
        do {
            return try await send(path, method: method, body: body, token: current)
        } catch where Self.isUnauthorized(error) {
            guard let renewed = try await github.refresh(replacing: current) else { throw error }
            return try await send(path, method: method, body: body, token: renewed)
        }
    }

    private func checkAccess() throws {
        try github?.checkAccess()
        try playAccount?.checkAccess()
    }

    private func send(_ path: String, method: String, body: Data?, token: String) async throws -> Data {
        try checkAccess()
        guard let url = URL(string: base + path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        if !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        return try checked(data, response)
    }

    func uploadPlayBuild(file: URL, edit: String) async throws -> Data {
        try checkAccess()
        guard var parts = URLComponents(string: base), parts.host == "androidpublisher.googleapis.com",
              parts.scheme == "https" else { throw URLError(.badURL) }
        let collection = file.pathExtension.lowercased() == "aab" ? "bundles" : "apks"
        parts.path = "/upload" + parts.path + "/\(edit)/\(collection)"
        parts.queryItems = [.init(name: "uploadType", value: "media")]
        guard let url = parts.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.upload(for: request, fromFile: file)
        return try checked(data, response)
    }

    private func checked(_ data: Data, _ response: URLResponse) throws -> Data {
        try checkAccess()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            throw HTTPFailure(status: http.statusCode)
        }
        return data
    }

    private struct HTTPFailure: LocalizedError {
        let status: Int

        var errorDescription: String? {
            switch status {
            case 401: String(localized: "Your session expired. Sign in again.")
            case 403: String(localized: "Access denied. Check your account permissions.")
            case 404: String(localized: "The requested item could not be found.")
            case 429: String(localized: "Too many requests. Try again later.")
            default: String(localized: "The request failed (HTTP \(status)).")
            }
        }
    }

    static func isUnauthorized(_ error: Error) -> Bool {
        if case .sessionExpired? = error as? GitHubAuthorization.Failure { return true }
        return (error as? HTTPFailure)?.status == 401
    }

    static func message(for error: Error, fallback: String.LocalizationValue) -> String? {
        if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled { return nil }
        if error is HTTPFailure || error is URLError || error is GitHubAuthorization.Failure || error is KeychainError {
            return error.localizedDescription
        }
        return String(localized: fallback)
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: await request(path))
    }

    static func github(_ path: String = "", token: String = "", session: GitHubSession? = nil) -> ProviderClient {
        .init(base: "https://api.github.com" + path, token: token, github: session)
    }
}
