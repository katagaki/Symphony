import Foundation

final class GitHubSession {
    struct Credential: Codable, Equatable {
        let accessToken: String
        var refreshToken: String? = nil
        var expiresAt: Date? = nil
    }

    private(set) var credential: Credential
    private let authorization: GitHubAuthorization?
    private let save: () throws -> Void
    private var invalidated = false
    private var needsSave = false
    private var refreshing: Task<Credential, Error>?

    init(
        credential: Credential,
        authorization: GitHubAuthorization? = .configured,
        save: @escaping () throws -> Void
    ) {
        self.credential = credential
        self.authorization = authorization
        self.save = save
    }

    func invalidate() {
        invalidated = true
    }

    func checkAccess() throws {
        if invalidated { throw CancellationError() }
    }

    func token() async throws -> String {
        try checkAccess()
        if needsSave, (try? save()) != nil { needsSave = false }
        if credential.refreshToken != nil, let expiry = credential.expiresAt, expiry < .now + 300,
           let renewed = try await refresh(replacing: credential.accessToken) {
            return renewed
        }
        return credential.accessToken
    }

    func refresh(replacing rejected: String) async throws -> String? {
        try checkAccess()
        guard credential.accessToken == rejected else { return credential.accessToken }
        guard let refreshToken = credential.refreshToken, let authorization else { return nil }
        if let refreshing { return try await refreshing.value.accessToken }
        // Refresh tokens work once, so a cancelled caller must not abandon the exchange.
        let task = Task {
            try self.checkAccess()
            let renewed = try await authorization.refresh(refreshToken)
            try self.checkAccess()
            self.credential = renewed
            self.needsSave = (try? self.save()) == nil
            return renewed
        }
        refreshing = task
        defer { if refreshing == task { refreshing = nil } }
        return try await task.value.accessToken
    }
}
