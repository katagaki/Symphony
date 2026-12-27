import Foundation

final class GitHubSession {
    struct Credential: Codable, Equatable {
        let accessToken: String
        var refreshToken: String? = nil
        var expiresAt: Date? = nil
    }

    static let shared = GitHubSession()

    private let authorization: GitHubAuthorization?
    private let load: () throws -> String?
    private let store: (String?) throws -> Void
    private var credential: Credential?
    private var needsSave = false
    private var refreshing: Task<Credential, Error>?

    init(
        authorization: GitHubAuthorization? = .configured,
        load: @escaping () throws -> String? = { try KeychainService.load(for: .githubToken) },
        store: @escaping (String?) throws -> Void = { value in
            if let value {
                try KeychainService.save(value, for: .githubToken)
            } else {
                KeychainService.delete(for: .githubToken)
            }
        }
    ) {
        self.authorization = authorization
        self.load = load
        self.store = store
    }

    func restore() throws -> Credential? {
        if let credential { return credential }
        guard let saved = try load(), !saved.isEmpty else { return nil }
        // Earlier versions saved the bare access token.
        credential = (try? JSONDecoder().decode(Credential.self, from: Data(saved.utf8))) ?? Credential(accessToken: saved)
        return credential
    }

    func save(_ credential: Credential) throws {
        try persist(credential)
        self.credential = credential
        needsSave = false
        refreshing = nil
    }

    func clear() {
        credential = nil
        needsSave = false
        refreshing = nil
        try? store(nil)
    }

    func token() async throws -> String? {
        guard let credential = try restore() else { return nil }
        if needsSave, (try? persist(credential)) != nil { needsSave = false }
        if credential.refreshToken != nil, let expiry = credential.expiresAt, expiry < .now + 300 {
            return try await refresh(replacing: credential.accessToken)
        }
        return credential.accessToken
    }

    func refresh(replacing rejected: String) async throws -> String? {
        guard let current = try restore() else { return nil }
        guard current.accessToken == rejected else { return current.accessToken }
        guard let refreshToken = current.refreshToken, let authorization else { return nil }
        if let refreshing { return try await refreshing.value.accessToken }
        // Refresh tokens work once, so a cancelled caller must not abandon the exchange.
        let task = Task {
            let renewed = try await authorization.refresh(refreshToken)
            guard self.credential == current else { throw CancellationError() }
            self.credential = renewed
            self.needsSave = (try? self.persist(renewed)) == nil
            return renewed
        }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        return try await task.value.accessToken
    }

    private func persist(_ credential: Credential) throws {
        try store(String(decoding: JSONEncoder().encode(credential), as: UTF8.self))
    }
}
