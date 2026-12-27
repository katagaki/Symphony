import Foundation
import Observation

@Observable
final class GitHubAccount {
    private struct Profile: Decodable { let login: String }

    private(set) var login: String?
    private(set) var repositories: [String] = []
    private(set) var signedIn = false
    private(set) var restoring = true
    private(set) var loading = false
    private(set) var error: String?
    private(set) var demo = false
    var history: [String: [Int: [GitHubRun]]] = [:]

    func restore(demo: Bool) {
        self.demo = demo
        login = nil
        repositories = []
        history = [:]
        error = nil
        restoring = false
        if demo {
            signedIn = true
            login = "yorigami"
            repositories = DemoData.apps.enumerated().map { index, app in
                (index.isMultiple(of: 2) ? "yorigami/" : "yorigami-labs/")
                    + app.attributes.name.lowercased().replacingOccurrences(of: " ", with: "-")
            }.sorted()
            return
        }
        do {
            signedIn = try GitHubSession.shared.restore() != nil
        } catch {
            signedIn = false
            self.error = ProviderClient.message(for: error, fallback: "Sign-in failed")
        }
    }

    func connect(_ credential: GitHubSession.Credential, repository: String? = nil) throws {
        try GitHubSession.shared.save(credential)
        UserDefaults.standard.set(repository ?? "", forKey: "githubRepository")
        repositories = repository.map { [$0] } ?? []
        error = nil
        signedIn = true
    }

    func disconnect() {
        guard !demo else { return }
        GitHubSession.shared.clear()
        UserDefaults.standard.removeObject(forKey: "githubRepository")
        login = nil
        repositories = []
        history = [:]
        signedIn = false
        error = nil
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
        guard signedIn, !demo, !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient.github()
            if login == nil {
                let profile: Profile? = try? await client.get("/user")
                try Task.checkCancellation()
                login = profile?.login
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
            repositories = Set(all.map(\.fullName)).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
        } catch {
            guard !Task.isCancelled else { return }
            if ProviderClient.isUnauthorized(error) { disconnect() }
            self.error = ProviderClient.message(for: error, fallback: "Could not load repositories.")
        }
    }
}

private struct GitHubRepository: Decodable {
    let fullName: String
    enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
    }
}
