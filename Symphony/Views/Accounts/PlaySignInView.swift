import SwiftUI

struct PlaySignInView: View {
    @Environment(PlayAuthorization.self) private var authorization
    @AppStorage("playPackage") private var package = ""
    @AppStorage("confirmPlayEdit") private var confirmEdit = true
    @State private var token = ""

    private var validPackage: Bool {
        package.wholeMatch(of: /[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+/) != nil
    }

    var body: some View {
        if PlayAuthorization.configured {
            SignInBanner(
                image: "PlayStoreLogo",
                title: "Google Play Console",
                message: "Sign in to view releases and manage staged rollouts.",
                error: authorization.signInError,
                showsToolbar: true
            ) {
                GoogleLoginButton(authorization: authorization)
                    .disabled(authorization.loading)
            }
            .onDisappear { authorization.clearSignInError() }
        } else {
            Form {
                Section {
                    TextField("Package name", text: $package)
                    SecureField("OAuth access token", text: $token)
                    Toggle("Confirm Before Editing", isOn: $confirmEdit)
                    Button("Connect") { authorization.connect(package: package, token: token) }
                        .disabled(!validPackage || token.isEmpty)
                } footer: {
                    Text("Google sign-in is not configured in this build. Use an androidpublisher access token.")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            }
            .navigationTitle("Google Play")
        }
    }
}
