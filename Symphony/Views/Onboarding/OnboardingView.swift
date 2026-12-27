import SwiftUI

struct OnboardingView: View {
    var body: some View {
        NavigationStack {
            SignInBanner(
                image: "AppStoreConnectLogo",
                title: "App Store Connect",
                message: "Connect your account to manage Xcode Cloud builds and App Store releases.",
                showsToolbar: true
            ) {
                SignInLink(service: .appStore).labelStyle(.titleOnly)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(.blue)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountsButton() }
            }
        }
    }
}

struct AppStoreSetupSheet: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(PlayPublishingSession.self) private var publishing
    @Environment(\.dismiss) private var dismiss
    @State private var draft = APIKeyDraft()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Image(decorative: "ForgeAnvil")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 128, height: 128)
                            .foregroundStyle(.tint)
                        Text("Onboarding.Description")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init())
                }
                .listRowBackground(Color.clear)
                .listSectionSpacing(.zero)

                Section {
                    Button {
                        authManager.enterDemoMode()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Onboarding.DemoMode")
                            Spacer()
                        }
                    }
                    .disabled(publishing.locked)
                } footer: {
                    Text("Onboarding.DemoModeFooter")
                }

                APIKeyFields(draft: $draft)

                if let error = authManager.validationError {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task {
                            await authManager.addAccount(
                                name: "",
                                issuerID: draft.issuerID,
                                keyID: draft.keyID,
                                privateKey: draft.privateKey
                            )
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if authManager.isValidating {
                                ProgressView()
                                    .padding(.trailing, 8)
                                Text("Onboarding.Connecting")
                            } else {
                                Text("Onboarding.Connect")
                            }
                            Spacer()
                        }
                    }
                    .disabled(!draft.isComplete || authManager.isValidating)
                }
            }
            .disabled(authManager.isValidating)
            .navigationTitle("App Store Connect")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(authManager.isValidating)
                }
            }
            .toolbarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(authManager.isValidating)
        .onAppear { authManager.validationError = nil }
        .onChange(of: authManager.isAuthenticated) {
            if authManager.isAuthenticated { dismiss() }
        }
    }
}
