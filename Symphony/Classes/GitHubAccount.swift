import Foundation
import Observation

@Observable
final class GitHubAccount {
    @Observable
    final class Connection: Identifiable {
        let id: UUID
        let session: GitHubSession
        fileprivate var userID: Int64?
        fileprivate(set) var login: String?
        fileprivate(set) var repositories: [String] = []
        fileprivate var repositoryTask: Task<Void, Never>?
        fileprivate(set) var expired = false
        fileprivate(set) var error: String?
        var history: [String: [Int: [GitHubRun]]] = [:]

        fileprivate init(id: UUID = UUID(), userID: Int64? = nil, login: String? = nil, session: GitHubSession) {
            self.id = id
            self.userID = userID
            self.login = login
            self.session = session
        }
    }

    private struct Profile: Decodable {
        let id: Int64?
        let login: String

        func matches(_ connection: Connection) -> Bool {
            if let id, let userID = connection.userID { return id == userID }
            return connection.login?.caseInsensitiveCompare(login) == .orderedSame
        }
    }

    private struct Stored: Codable {
        struct Entry: Codable {
            let id: UUID
            let userID: Int64?
            let login: String?
            let credential: GitHubSession.Credential
        }
        let accounts: [Entry]
        let selectedID: UUID?
    }

    private(set) var accounts: [Connection] = []
    private(set) var selectedID: UUID?
    private(set) var restoring = true
    private(set) var demo = false
    private var loaded = false
    private var pendingSignIn: UUID?
    private var restoreError: String?

    var selected: Connection? { accounts.first { $0.id == selectedID } }
    var signedIn: Bool { selected.map { !$0.expired } ?? false }
    var login: String? { selected?.login }
    var repositories: [String] { selected?.repositories ?? [] }
    var loading: Bool { selected?.repositoryTask != nil }
    var error: String? { selected?.error ?? restoreError }

    func restore(demo: Bool) {
        guard demo != self.demo || !loaded else { return }
        self.demo = demo
        pendingSignIn = nil
        for connection in accounts { connection.session.invalidate() }
        accounts = []
        selectedID = nil
        loaded = false
        restoring = false
        restoreError = nil
        if demo {
            #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
            let sample = Connection(login: "school-labs", session: GitHubSession(credential: .init(accessToken: "")) {})
            let projects = ["abydos-rail", "club-radio", "game-lab", "harbor-map", "star-club", "tea-party"]
            sample.repositories = projects.map { "school-labs/" + $0 }
            #else
            let sample = Connection(login: "yorigami", session: GitHubSession(credential: .init(accessToken: "")) {})
            sample.repositories = DemoData.apps.enumerated().map { index, app in
                (index.isMultiple(of: 2) ? "yorigami/" : "yorigami-labs/")
                    + app.attributes.name.lowercased().replacingOccurrences(of: " ", with: "-")
            }.sorted()
            #endif
            accounts = [sample]
            selectedID = sample.id
            loaded = true
            return
        }
        do {
            try load()
        } catch {
            restoreError = ProviderClient.message(for: error, fallback: "Sign-in failed")
        }
    }

    func connect(_ credential: GitHubSession.Credential, repository: String? = nil) async throws {
        // Saving replaces the whole stored list, so it must have been read first.
        if !loaded { try load() }
        let attempt = UUID()
        pendingSignIn = attempt
        defer { if pendingSignIn == attempt { pendingSignIn = nil } }
        let profile: Profile? = try? await ProviderClient.github(token: credential.accessToken).get("/user")
        try Task.checkCancellation()
        guard pendingSignIn == attempt, !demo else { throw CancellationError() }
        let connection = Connection(userID: profile?.id, login: profile?.login, session: session(credential))
        connection.repositories = repository.map { [$0] } ?? []
        let remaining = accounts.filter { profile?.matches($0) != true }
        try update(remaining + [connection], selectedID: connection.id)
        UserDefaults.standard.set(repository ?? "", forKey: "githubRepository")
    }

    func select(_ connection: Connection) throws {
        guard connection.id != selectedID, accounts.contains(where: { $0 === connection }) else { return }
        try update(accounts, selectedID: connection.id)
        connection.expired = false
        connection.error = nil
    }

    func remove(_ connection: Connection) throws {
        guard accounts.contains(where: { $0 === connection }) else { return }
        let remaining = accounts.filter { $0 !== connection }
        try update(remaining, selectedID: connection.id == selectedID ? remaining.first?.id : selectedID)
    }

    func disconnectAll() throws {
        guard !demo else { return }
        try update([], selectedID: nil)
        restoreError = nil
    }

    func client(_ repository: String) -> ProviderClient {
        .github("/repos/" + repository, session: selected?.session)
    }

    func sections(matching filter: String) -> [(owner: String, repositories: [String])] {
        let visible = repositories.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }
        return Dictionary(grouping: visible) { String($0.prefix { $0 != "/" }) }
            .map { (owner: $0.key, repositories: $0.value) }
            .sorted {
                if ($0.owner == login) != ($1.owner == login) { return $0.owner == login }
                return $0.owner.localizedStandardCompare($1.owner) == .orderedAscending
            }
    }

    func reload() async {
        guard !demo, let connection = selected, !connection.expired else { return }
        if let task = connection.repositoryTask { return await task.value }
        connection.error = nil
        // A tab change must not cancel a refresh shared with another window.
        let task = Task { await loadRepositories(for: connection) }
        connection.repositoryTask = task
        await task.value
        connection.repositoryTask = nil
    }

    private func loadRepositories(for connection: Connection) async {
        do {
            let client = ProviderClient.github(session: connection.session)
            if connection.login == nil {
                let profile: Profile? = try? await client.get("/user")
                try Task.checkCancellation()
                if let profile { try identify(connection, as: profile) }
                guard accounts.contains(where: { $0 === connection }) else { return }
            }
            var all: [GitHubRepository] = []
            var page = 1
            while true {
                let path = "/user/repos?sort=full_name&per_page=100&page=\(page)"
                let result: [GitHubRepository] = try await client.get(path)
                try Task.checkCancellation()
                all += result
                if result.count < 100 { break }
                page += 1
            }
            connection.repositories = Set(all.map(\.fullName)).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
        } catch {
            guard !Task.isCancelled else { return }
            if ProviderClient.isUnauthorized(error) { connection.expired = true }
            connection.error = ProviderClient.message(for: error, fallback: "Could not load repositories.")
        }
    }

    private func update(_ accounts: [Connection], selectedID: UUID?) throws {
        try save(accounts, selectedID: selectedID)
        for connection in self.accounts where !accounts.contains(where: { $0 === connection }) {
            connection.session.invalidate()
        }
        self.accounts = accounts
        if accounts.isEmpty { pendingSignIn = nil }
        if self.selectedID != selectedID {
            self.selectedID = selectedID
            UserDefaults.standard.removeObject(forKey: "githubRepository")
        }
    }

    private func identify(_ connection: Connection, as profile: Profile) throws {
        guard accounts.contains(where: { $0 === connection }) else { return }
        // Sign-ins append in order, but profile requests can finish out of order.
        let matches = accounts.filter { $0 === connection || profile.matches($0) }
        guard let newest = matches.last else { return }
        let obsolete = Set(matches.dropLast().map(\.id))
        let remaining = accounts.filter { !obsolete.contains($0.id) }
        let selection = selectedID.map { obsolete.contains($0) ? newest.id : $0 }
        let previous = (connection.userID, connection.login)
        connection.userID = profile.id
        connection.login = profile.login
        do {
            try update(remaining, selectedID: selection)
        } catch {
            (connection.userID, connection.login) = previous
            throw error
        }
    }

    private func session(_ credential: GitHubSession.Credential) -> GitHubSession {
        GitHubSession(credential: credential) { [weak self] in
            guard let self, loaded, !accounts.isEmpty else { return }
            try save(accounts, selectedID: selectedID)
        }
    }

    private func save(_ accounts: [Connection], selectedID: UUID?) throws {
        guard !demo else { return }
        guard !accounts.isEmpty else {
            try KeychainService.delete(for: .githubToken)
            try KeychainService.delete(for: .githubAccounts)
            return
        }
        let entries = accounts.map {
            Stored.Entry(id: $0.id, userID: $0.userID, login: $0.login, credential: $0.session.credential)
        }
        try KeychainService.save(Stored(accounts: entries, selectedID: selectedID), for: .githubAccounts)
    }

    private func load() throws {
        if let stored = try KeychainService.load(Stored.self, for: .githubAccounts) {
            try KeychainService.delete(for: .githubToken)
            accounts = stored.accounts.map {
                Connection(id: $0.id, userID: $0.userID, login: $0.login, session: session($0.credential))
            }
            selectedID = accounts.first { $0.id == stored.selectedID }?.id ?? accounts.first?.id
        } else if let saved = try KeychainService.load(for: .githubToken), !saved.isEmpty {
            // Earlier versions kept one account, and before that a bare access token.
            let credential: GitHubSession.Credential
            if saved.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                guard let decoded = try? JSONDecoder().decode(GitHubSession.Credential.self, from: Data(saved.utf8)) else {
                    throw KeychainError.invalidData
                }
                credential = decoded
            } else {
                credential = .init(accessToken: saved)
            }
            let connection = Connection(session: session(credential))
            try save([connection], selectedID: connection.id)
            try KeychainService.delete(for: .githubToken)
            accounts = [connection]
            selectedID = connection.id
        }
        loaded = true
        restoreError = nil
    }
}

private struct GitHubRepository: Decodable {
    let fullName: String
    enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
    }
}
