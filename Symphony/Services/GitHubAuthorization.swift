import Foundation

struct GitHubAuthorization {
    struct Code: Decodable {
        let device_code: String
        let user_code: String
        let verification_uri: URL
        let expires_in: Int
        let interval: Int
    }

    private struct Response: Decodable {
        let access_token: String?
        let error: String?
        let interval: Int?
    }

    static var configured: GitHubAuthorization? {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GitHubClientID") as? String,
              !id.isEmpty, id != "unconfigured" else { return nil }
        return GitHubAuthorization(clientID: id)
    }

    let clientID: String
    var session: URLSession = .shared

    func begin() async throws -> Code {
        try await post("device/code", ["scope": "repo"])
    }

    func authorize(_ code: Code, isActive: () -> Bool = { true }) async throws -> String {
        let deadline = ContinuousClock.now + .seconds(code.expires_in)
        var interval = max(1, code.interval)
        var interruptions = 0
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .seconds(interval))
            while !isActive() && ContinuousClock.now < deadline {
                try await Task.sleep(for: .seconds(1))
            }
            guard ContinuousClock.now < deadline else { break }
            let result: Response
            do {
                result = try await post("oauth/access_token", [
                    "device_code": code.device_code,
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
                ])
                interruptions = 0
            } catch let error as URLError where !Task.isCancelled && interruptions < 3 {
                switch error.code {
                case .networkConnectionLost, .timedOut, .notConnectedToInternet, .cannotConnectToHost,
                     .cannotFindHost, .dnsLookupFailed, .resourceUnavailable, .cancelled:
                    interruptions += 1
                    continue
                default: throw error
                }
            }
            if let token = result.access_token, !token.isEmpty { return token }
            switch result.error {
            case "authorization_pending": continue
            case "slow_down": interval = max(interval + 5, result.interval ?? 0)
            default: throw failure(result)
            }
        }
        throw Failure.expired
    }

    enum Failure: LocalizedError {
        case expired, denied, unknown

        var errorDescription: String? {
            switch self {
            case .expired: String(localized: "This code expired. Sign in again to get a new code.")
            case .denied: String(localized: "GitHub access was denied.")
            case .unknown: String(localized: "Sign-in failed")
            }
        }
    }

    private func failure(_ response: Response) -> Failure {
        switch response.error {
        case "expired_token": .expired
        case "access_denied": .denied
        default: .unknown
        }
    }

    private func post<T: Decodable>(_ path: String, _ parameters: [String: String]) async throws -> T {
        var request = URLRequest(url: URL(string: "https://github.com/login/" + path)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(parameters.merging(["client_id": clientID]) { _, id in id })
        let (data, response) = try await session.data(for: request)
        if let error = try? JSONDecoder().decode(Response.self, from: data),
           error.error != nil, error.error != "authorization_pending", error.error != "slow_down" {
            throw failure(error)
        }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if (500...599).contains(http.statusCode) { throw URLError(.resourceUnavailable) }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
