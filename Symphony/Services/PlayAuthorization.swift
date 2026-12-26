@preconcurrency import GoogleSignIn
import SwiftUI

struct PlayApp: Decodable {
    let packageName: String
    let displayName: String?
}

@Observable
final class PlayAuthorization {
    private struct Page: Decodable {
        let apps: [PlayApp]?
        let nextPageToken: String?
    }

    private let scopes = ["https://www.googleapis.com/auth/androidpublisher",
                          "https://www.googleapis.com/auth/playdeveloperreporting"]
    private(set) var user: GIDGoogleUser?
    private(set) var apps: [PlayApp] = []
    private(set) var loading = false
    private(set) var error: String?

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
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        user = nil
        apps = []
        error = nil
    }

    func token() async throws -> String {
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
        var results: [PlayApp] = []
        var page: String?
        repeat {
            var query = URLComponents()
            var items = [URLQueryItem(name: "pageSize", value: "1000")]
            if let page { items.append(URLQueryItem(name: "pageToken", value: page)) }
            query.queryItems = items
            let result: Page = try await client.get("/v1beta1/apps:search?" + (query.percentEncodedQuery ?? ""))
            results += result.apps ?? []
            page = result.nextPageToken
        } while page?.isEmpty == false
        apps = results.sorted { ($0.displayName ?? $0.packageName) < ($1.displayName ?? $1.packageName) }
    }
}

struct GoogleLoginButton: UIViewRepresentable {
    let authorization: PlayAuthorization

    func makeUIView(context: Context) -> GIDSignInButton {
        let button = GIDSignInButton()
        button.style = .wide
        button.addAction(UIAction { [weak button] _ in
            guard var presenter = button?.window?.rootViewController else { return }
            while let next = presenter.presentedViewController { presenter = next }
            Task { await authorization.signIn(from: presenter) }
        }, for: .touchUpInside)
        return button
    }

    func updateUIView(_ uiView: GIDSignInButton, context: Context) {
        uiView.colorScheme = context.environment.colorScheme == .dark ? .dark : .light
    }
}
