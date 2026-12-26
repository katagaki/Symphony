import Foundation

struct ProviderClient {
    let base: String
    let token: String
    var session: URLSession = .shared

    func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        guard let url = URL(string: base + path) else { throw URLError(.badURL) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        if !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let details = json?["error"] as? [String: Any] ?? json
            let message = details?["message"] as? String ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw NSError(domain: "Provider", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: message])
        }
        return data
    }

    func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: await request(path))
    }

    static func github(_ repository: String, token: String) -> ProviderClient {
        .init(base: "https://api.github.com/repos/\(repository)", token: token)
    }
}
