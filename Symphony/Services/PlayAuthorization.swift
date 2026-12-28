@preconcurrency import GoogleSignIn
import SwiftUI

@Observable
final class PlayAccount: Identifiable {
    fileprivate enum Credential {
        case google(GIDGoogleUser, save: () throws -> Void)
        case token(String)
    }

    let id: UUID
    let name: String
    let detail: String?
    fileprivate let identity: String
    fileprivate let credential: Credential
    private var needsSave = false
    fileprivate(set) var apps: [PlayApp] = []
    fileprivate(set) var isRemoved = false
    fileprivate(set) var loading = false
    fileprivate(set) var error: String?

    fileprivate init(id: UUID, user: GIDGoogleUser, save: @escaping () throws -> Void) {
        let profile = user.profile
        self.id = id
        name = profile?.name ?? profile?.email ?? "Google Play"
        detail = profile?.email
        identity = user.userID ?? profile?.email ?? id.uuidString
        credential = .google(user, save: save)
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
        try checkAccess()
        switch credential {
        case .google(let user, let save):
            let access = user.accessToken
            let refresh = user.refreshToken
            let updated = try await user.refreshTokensIfNeeded()
            try checkAccess()
            if needsSave || updated.accessToken != access || updated.refreshToken != refresh {
                needsSave = (try? save()) == nil
            }
            return updated.accessToken.tokenString
        case .token(let token):
            return token
        }
    }

    func checkAccess() throws {
        if isRemoved { throw CancellationError() }
    }

    func reload() async {
        guard case .google = credential, !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient(base: "https://playdeveloperreporting.googleapis.com",
                                        token: try await token(), playAccount: self)
            apps = try await client.playApps()
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Apps.FailedToLoad")
        }
    }
}

@Observable
final class PlayAuthorization {
    private enum SignOutError: Error {
        case authenticating, stillSignedIn
    }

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
        guard accounts.isEmpty, GIDSignIn.sharedInstance.hasPreviousSignIn() else { return }
        await authenticate(restoring: true) { try await GIDSignIn.sharedInstance.restorePreviousSignIn() }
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

    func select(_ account: PlayAccount) throws {
        guard account.id != selectedID, accounts.contains(where: { $0 === account }) else { return }
        try update(accounts, selectedID: account.id)
    }

    func remove(_ account: PlayAccount) throws {
        guard accounts.contains(where: { $0 === account }) else { return }
        if accounts.count == 1 { return try signOutAll() }
        let remaining = accounts.filter { $0 !== account }
        try update(remaining, selectedID: selectedID == account.id ? remaining.first?.id : selectedID)
    }

    func signOutAll() throws {
        if Self.configured {
            guard !authenticating else { throw SignOutError.authenticating }
            GIDSignIn.sharedInstance.signOut()
            guard !GIDSignIn.sharedInstance.hasPreviousSignIn() else { throw SignOutError.stillSignedIn }
        }
        try update([], selectedID: nil)
        signInError = nil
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

    private func authenticate(restoring: Bool = false, _ action: () async throws -> GIDGoogleUser) async {
        guard !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        signInError = nil
        do {
            if !loaded { try load() }
            let user = try await action()
            guard Set(scopes).isSubset(of: user.grantedScopes ?? []) else {
                GIDSignIn.sharedInstance.signOut()
                signInError = String(localized: "Allow both Google Play permissions to continue.")
                return
            }
            do {
                try add(account(user: user))
            } catch {
                // Keep the only copy of a legacy sign-in until migration succeeds.
                if !restoring { GIDSignIn.sharedInstance.signOut() }
                throw error
            }
            GIDSignIn.sharedInstance.signOut()
        } catch {
            let failure = error as NSError
            guard failure.domain != kGIDSignInErrorDomain || failure.code != GIDSignInError.Code.canceled.rawValue else { return }
            signInError = ProviderClient.message(for: error, fallback: "Sign-in failed")
        }
    }

    private func account(id: UUID = UUID(), user: GIDGoogleUser) -> PlayAccount {
        PlayAccount(id: id, user: user) { [weak self] in
            guard let self else { return }
            try save(accounts, selectedID: selectedID)
        }
    }

    private func add(_ account: PlayAccount) throws {
        let remaining = accounts.filter { $0.identity != account.identity }
        try update(remaining + [account], selectedID: account.id)
    }

    private func update(_ accounts: [PlayAccount], selectedID: UUID?) throws {
        try save(accounts, selectedID: selectedID)
        for account in self.accounts where !accounts.contains(where: { $0 === account }) {
            account.isRemoved = true
        }
        self.accounts = accounts
        self.selectedID = selectedID
    }

    private func save(_ accounts: [PlayAccount], selectedID: UUID?) throws {
        guard Self.configured else { return }
        let entries: [Stored.Entry] = try accounts.compactMap { account in
            guard case .google(let user, _) = account.credential else { return nil }
            let data = try NSKeyedArchiver.archivedData(withRootObject: user, requiringSecureCoding: true)
            return .init(id: account.id, user: data)
        }
        guard !entries.isEmpty else {
            try KeychainService.delete(for: .playAccounts)
            return
        }
        try KeychainService.save(Stored(accounts: entries, selectedID: selectedID), for: .playAccounts)
    }

    private func load() throws {
        if let stored = try KeychainService.load(Stored.self, for: .playAccounts) {
            accounts = try stored.accounts.map { entry in
                guard let user = try? NSKeyedUnarchiver.unarchivedObject(ofClass: GIDGoogleUser.self, from: entry.user) else {
                    throw KeychainError.invalidData
                }
                return account(id: entry.id, user: user)
            }
            selectedID = accounts.first { $0.id == stored.selectedID }?.id ?? accounts.first?.id
        }
        loaded = true
    }
}
