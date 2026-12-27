import SwiftUI

struct OnboardingView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @State private var showingSetup = false

    var body: some View {
        SignInBanner(
            image: "AppStoreConnectLogo",
            title: "App Store Connect",
            message: "Connect your account to manage Xcode Cloud builds and App Store releases."
        ) {
            Button("Set Up") {
                authManager.validationError = nil
                showingSetup = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.blue)
        }
        .sheet(isPresented: $showingSetup) {
            AppStoreSetupSheet()
        }
    }
}

private struct AppStoreSetupSheet: View {
    @Environment(AuthenticationManager.self) private var authManager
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
    }
}
