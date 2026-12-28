import SwiftUI

struct GitHubSignInView: View {
    @Environment(GitHubAccount.self) private var account
    @Environment(\.colorScheme) private var colorScheme
    @State private var code: GitHubAuthorization.Code?
    @State private var authorizing = false
    @State private var name = ""
    @State private var token = ""
    @State private var error: String?

    private let explanation: LocalizedStringKey =
        "GitHub will request full access to public and private repositories for workflows and commit comparisons."

    private var shownError: String? { error ?? (account.signedIn ? nil : account.error) }

    var body: some View {
        if let auth = GitHubAuthorization.configured {
            if authorizing {
                GitHubCodeBanner(code: code) { authorizing = false }
                    .task { await signIn(auth) }
            } else {
                SignInBanner(
                    image: "GitHubActionsMark",
                    title: "GitHub Actions",
                    message: explanation,
                    error: shownError,
                    showsToolbar: true
                ) {
                    Button { authorizing = true } label: {
                        HStack(spacing: 12) {
                            Image(decorative: "GitHubActionsMark").resizable().frame(width: 20, height: 20)
                            Text("Sign in with GitHub").font(.callout.weight(.medium))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .foregroundStyle(colorScheme == .dark ? Color.black : .white)
                        .background(colorScheme == .dark ? Color.white : .black, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        } else {
            Form {
                Section {
                    TextField("owner/repository", text: $name)
                    SecureField("GitHub access token", text: $token)
                    Button("Connect") { authorizing = true }
                        .disabled(name.wholeMatch(of: /[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+/) == nil || token.isEmpty)
                } footer: {
                    Text("GitHub sign-in is not configured in this build. You can use a personal access token.")
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                if authorizing { ProgressView().task { await connect() } }
                if let error = shownError { Text(error).foregroundStyle(.red) }
            }
            .disabled(authorizing)
            .navigationTitle("Actions")
        }
    }

    private func signIn(_ auth: GitHubAuthorization) async {
        error = nil
        defer { authorizing = false; code = nil }
        do {
            let challenge = try await auth.begin()
            try Task.checkCancellation()
            code = challenge
            let credential = try await auth.authorize(challenge) { UIApplication.shared.applicationState == .active }
            try Task.checkCancellation()
            try await account.connect(credential)
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Sign-in failed")
        }
    }

    private func connect() async {
        defer { authorizing = false }
        error = nil
        do {
            let client = ProviderClient.github("/repos/" + name, token: token)
            let _: GitHubWorkflows = try await client.get("/actions/workflows?per_page=1")
            try Task.checkCancellation()
            try await account.connect(.init(accessToken: token), repository: name)
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Could not load workflows.")
        }
    }
}

private struct GitHubCodeBanner: View {
    let code: GitHubAuthorization.Code?
    let cancel: () -> Void

    var body: some View {
        SignInBanner(
            image: "GitHubActionsMark",
            title: "GitHub Actions",
            message: "Enter this code on GitHub, then return to Forge.",
            showsToolbar: true
        ) {
            if let code {
                Text(code.user_code)
                    .font(.largeTitle.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.quaternary, in: .rect(cornerRadius: 16))
                Button {
                    UIPasteboard.general.string = code.user_code
                    UIApplication.shared.open(code.verification_uri)
                } label: {
                    Label("Copy Code and Open GitHub", systemImage: "doc.on.doc")
                        .font(.callout.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.primary)
                .foregroundStyle(Color(uiColor: .systemBackground))
            } else {
                ProgressView()
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { cancel() }
            }
        }
    }
}
