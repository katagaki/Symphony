@preconcurrency import GoogleSignIn
import SwiftUI

@Observable
final class PlayAuthorization {
    private let scopes = ["https://www.googleapis.com/auth/androidpublisher",
                          "https://www.googleapis.com/auth/playdeveloperreporting"]
    private(set) var user: GIDGoogleUser?
    private(set) var apps: [PlayApp] = []
    private(set) var loading = false
    private(set) var error: String?
    private var manualToken: String?
    var signedIn: Bool { user != nil || manualToken != nil }
    var accountName: String { user?.profile?.email ?? apps.first?.packageName ?? "Google Play" }

    static var configured: Bool {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else { return false }
        return id.hasSuffix(".apps.googleusercontent.com") && !id.hasPrefix("unconfigured.") && !id.hasPrefix(".")
    }

    func restore() async {
        guard Self.configured, user == nil, !loading, GIDSignIn.sharedInstance.hasPreviousSignIn() else { return }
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
        manualToken = token
        apps = [PlayApp(packageName: package, displayName: nil)]
    }

    private func authenticate(_ action: () async throws -> GIDGoogleUser) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let account = try await action()
            guard Set(scopes).isSubset(of: account.grantedScopes ?? []) else {
                signOut()
                error = String(localized: "Allow both Google Play permissions to continue.")
                return
            }
            user = account
            try await discover()
        } catch {
            let failure = error as NSError
            guard failure.domain != kGIDSignInErrorDomain || failure.code != GIDSignInError.Code.canceled.rawValue else { return }
            self.error = ProviderClient.message(for: error, fallback: user == nil ? "Sign-in failed" : "Apps.FailedToLoad")
        }
    }

    func signOut() {
        if Self.configured { GIDSignIn.sharedInstance.signOut() }
        user = nil
        manualToken = nil
        apps = []
        error = nil
    }

    func token() async throws -> String {
        if let manualToken { return manualToken }
        guard let user else { throw URLError(.userAuthenticationRequired) }
        let refreshed = try await user.refreshTokensIfNeeded()
        return refreshed.accessToken.tokenString
    }

    func reload() async {
        guard let user else { return }
        await authenticate { user }
    }

    private func discover() async throws {
        let client = ProviderClient(base: "https://playdeveloperreporting.googleapis.com", token: try await token())
        apps = try await client.playApps()
    }
}
