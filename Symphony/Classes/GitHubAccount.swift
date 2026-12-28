import Foundation
import Observation

@Observable
final class GitHubAccount {
    @Observable
    final class Connection: Identifiable {
        let id: UUID
        let session: GitHubSession
        fileprivate(set) var login: String?
        fileprivate(set) var repositories: [String] = []
        fileprivate(set) var loading = false
        fileprivate(set) var expired = false
        fileprivate(set) var error: String?

        fileprivate init(id: UUID = UUID(), login: String? = nil, session: GitHubSession) {
            self.id = id
            self.login = login
            self.session = session
        }
    }

    private struct Profile: Decodable { let login: String }

    private struct Stored: Codable {
        struct Entry: Codable {
            let id: UUID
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
    private var restoreError: String?
    var history: [String: [Int: [GitHubRun]]] = [:]

    var selected: Connection? { accounts.first { $0.id == selectedID } }
    var signedIn: Bool { selected.map { !$0.expired } ?? false }
    var login: String? { selected?.login }
    var repositories: [String] { selected?.repositories ?? [] }
    var loading: Bool { selected?.loading ?? false }
    var error: String? { selected?.error ?? restoreError }

    func restore(demo: Bool) {
        guard demo != self.demo || !loaded else { return }
        self.demo = demo
        accounts = []
        selectedID = nil
        history = [:]
        loaded = false
        restoring = false
        restoreError = nil
        if demo {
            let sample = Connection(login: "yorigami", session: GitHubSession(credential: .init(accessToken: "")) {})
            sample.repositories = DemoData.apps.enumerated().map { index, app in
                (index.isMultiple(of: 2) ? "yorigami/" : "yorigami-labs/")
                    + app.attributes.name.lowercased().replacingOccurrences(of: " ", with: "-")
            }.sorted()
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
        let profile: Profile? = try? await ProviderClient.github(token: credential.accessToken).get("/user")
        try Task.checkCancellation()
        let connection = Connection(login: profile?.login, session: session(credential))
        connection.repositories = repository.map { [$0] } ?? []
        let previous = (accounts, selectedID)
        if let login = profile?.login { accounts.removeAll { $0.login == login } }
        accounts.append(connection)
        selectedID = connection.id
        do {
            try save()
        } catch {
            (accounts, selectedID) = previous
            throw error
        }
        history = [:]
        UserDefaults.standard.set(repository ?? "", forKey: "githubRepository")
    }

    func select(_ connection: Connection) {
        guard connection.id != selectedID else { return }
        connection.expired = false
        connection.error = nil
        changeSelection(to: connection.id)
        try? save()
    }

    func remove(_ connection: Connection) {
        accounts.removeAll { $0.id == connection.id }
        if selectedID == connection.id { changeSelection(to: accounts.first?.id) }
        try? save()
    }

    func disconnectAll() {
        guard !demo else { return }
        accounts = []
        changeSelection(to: nil)
        try? save()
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
        guard !demo, let connection = selected, !connection.expired, !connection.loading else { return }
        connection.loading = true
        defer { connection.loading = false }
        connection.error = nil
        do {
            let client = ProviderClient.github(session: connection.session)
            if connection.login == nil {
                let profile: Profile? = try? await client.get("/user")
                try Task.checkCancellation()
                if let login = profile?.login { identify(connection, as: login) }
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

    private func changeSelection(to id: UUID?) {
        selectedID = id
        history = [:]
        UserDefaults.standard.removeObject(forKey: "githubRepository")
    }

    private func identify(_ connection: Connection, as login: String) {
        guard accounts.contains(where: { $0.id == connection.id }) else { return }
        connection.login = login
        accounts.removeAll { $0.id != connection.id && $0.login == login }
        try? save()
    }

    private func session(_ credential: GitHubSession.Credential) -> GitHubSession {
        GitHubSession(credential: credential) { [weak self] in try self?.save() }
    }

    private func save() throws {
        guard !demo else { return }
        guard !accounts.isEmpty else {
            KeychainService.delete(for: .githubAccounts)
            return
        }
        let entries = accounts.map { Stored.Entry(id: $0.id, login: $0.login, credential: $0.session.credential) }
        try KeychainService.save(Stored(accounts: entries, selectedID: selectedID), for: .githubAccounts)
    }

    private func load() throws {
        if let stored = try KeychainService.load(Stored.self, for: .githubAccounts) {
            accounts = stored.accounts.map {
                Connection(id: $0.id, login: $0.login, session: session($0.credential))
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
            accounts = [connection]
            selectedID = connection.id
            if (try? save()) != nil { KeychainService.delete(for: .githubToken) }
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
