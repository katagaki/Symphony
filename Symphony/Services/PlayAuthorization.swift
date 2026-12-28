@preconcurrency import GoogleSignIn
import SwiftUI

@Observable
final class PlayAccount: Identifiable {
    fileprivate enum Credential {
        case google(GIDGoogleUser)
        case token(String)
    }

    let id: UUID
    let name: String
    let detail: String?
    fileprivate let identity: String
    fileprivate let credential: Credential
    fileprivate(set) var apps: [PlayApp] = []
    fileprivate(set) var loading = false
    fileprivate(set) var error: String?

    fileprivate init(id: UUID = UUID(), user: GIDGoogleUser) {
        let profile = user.profile
        self.id = id
        name = profile?.name ?? profile?.email ?? "Google Play"
        detail = profile?.email
        identity = user.userID ?? profile?.email ?? id.uuidString
        credential = .google(user)
    }

    fileprivate init(package: String, token: String) {
        id = UUID()
        name = package
        detail = nil
        identity = package
        credential = .token(token)
        apps = [PlayApp(packageName: package, displayName: nil)]
    }

    func token() async throws -> String {
        switch credential {
        case .google(let user): try await user.refreshTokensIfNeeded().accessToken.tokenString
        case .token(let token): token
        }
    }

    func reload() async {
        guard case .google = credential, !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient(base: "https://playdeveloperreporting.googleapis.com", token: try await token())
            apps = try await client.playApps()
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Apps.FailedToLoad")
        }
    }
}

@Observable
final class PlayAuthorization {
    private struct Stored: Codable {
        struct Entry: Codable {
            let id: UUID
            let user: Data
        }
        let accounts: [Entry]
        let selectedID: UUID?
    }

    private let scopes = ["https://www.googleapis.com/auth/androidpublisher",
                          "https://www.googleapis.com/auth/playdeveloperreporting"]
    private(set) var accounts: [PlayAccount] = []
    private(set) var selectedID: UUID?
    private(set) var signInError: String?
    private var authenticating = false
    private var loaded = false

    var selected: PlayAccount? { accounts.first { $0.id == selectedID } }
    var signedIn: Bool { selected != nil }
    var apps: [PlayApp] { selected?.apps ?? [] }
    var loading: Bool { authenticating || selected?.loading == true }
    var error: String? { selected?.error }

    static var configured: Bool {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else { return false }
        return id.hasSuffix(".apps.googleusercontent.com") && !id.hasPrefix("unconfigured.") && !id.hasPrefix(".")
    }

    func restore() async {
        guard Self.configured, !authenticating else { return }
        if !loaded {
            do {
                try load()
                signInError = nil
            } catch {
                signInError = ProviderClient.message(for: error, fallback: "Sign-in failed")
                return
            }
        }
        // Earlier versions left their only account in Google's own storage.
        guard GIDSignIn.sharedInstance.hasPreviousSignIn() else { return }
        await authenticate { try await GIDSignIn.sharedInstance.restorePreviousSignIn() }
    }

    func signIn(from presenter: UIViewController) async {
        await authenticate {
            try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: nil,
                                                      additionalScopes: self.scopes).user
        }
    }

    func connect(package: String, token: String) {
        guard !Self.configured else { return }
        try? add(PlayAccount(package: package, token: token))
    }

    func select(_ account: PlayAccount) {
        guard account.id != selectedID else { return }
        selectedID = account.id
        try? save()
    }

    func remove(_ account: PlayAccount) {
        accounts.removeAll { $0.id == account.id }
        if selectedID == account.id { selectedID = accounts.first?.id }
        try? save()
    }

    func signOutAll() {
        accounts = []
        selectedID = nil
        signInError = nil
        try? save()
    }

    func clearSignInError() {
        signInError = nil
    }

    func token() async throws -> String {
        guard let selected else { throw URLError(.userAuthenticationRequired) }
        return try await selected.token()
    }

    func reload() async {
        await selected?.reload()
    }

    private func authenticate(_ action: () async throws -> GIDGoogleUser) async {
        guard !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        signInError = nil
        do {
            let user = try await action()
            guard Set(scopes).isSubset(of: user.grantedScopes ?? []) else {
                GIDSignIn.sharedInstance.signOut()
                signInError = String(localized: "Allow both Google Play permissions to continue.")
                return
            }
            // Saving replaces the whole stored list, so it must have been read first.
            if !loaded { try load() }
            try add(PlayAccount(user: user))
            // Google's SDK holds one user at a time, so Forge stores each account itself.
            GIDSignIn.sharedInstance.signOut()
        } catch {
            let failure = error as NSError
            guard failure.domain != kGIDSignInErrorDomain || failure.code != GIDSignInError.Code.canceled.rawValue else { return }
            signInError = ProviderClient.message(for: error, fallback: "Sign-in failed")
        }
    }

    private func add(_ account: PlayAccount) throws {
        let previous = (accounts, selectedID)
        accounts.removeAll { $0.identity == account.identity }
        accounts.append(account)
        selectedID = account.id
        do {
            try save()
        } catch {
            (accounts, selectedID) = previous
            throw error
        }
    }

    private func save() throws {
        guard Self.configured else { return }
        let entries: [Stored.Entry] = try accounts.compactMap { account in
            guard case .google(let user) = account.credential else { return nil }
            let data = try NSKeyedArchiver.archivedData(withRootObject: user, requiringSecureCoding: true)
            return .init(id: account.id, user: data)
        }
        guard !entries.isEmpty else {
            KeychainService.delete(for: .playAccounts)
            return
        }
        try KeychainService.save(Stored(accounts: entries, selectedID: selectedID), for: .playAccounts)
    }

    private func load() throws {
        if let stored = try KeychainService.load(Stored.self, for: .playAccounts) {
            accounts = stored.accounts.compactMap { entry in
                (try? NSKeyedUnarchiver.unarchivedObject(ofClass: GIDGoogleUser.self, from: entry.user))
                    .map { PlayAccount(id: entry.id, user: $0) }
            }
            selectedID = accounts.first { $0.id == stored.selectedID }?.id ?? accounts.first?.id
        }
        loaded = true
    }
}
