import SwiftUI

struct OnboardingView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @State private var draft = APIKeyDraft()
    @State private var gearRotation: Double = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        ZStack {
                            Image("ConductorGear")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 128, height: 128)
                                .foregroundStyle(.tint)
                                .rotationEffect(.degrees(gearRotation))
                                .onAppear {
                                    withAnimation(
                                        .linear(duration: 30)
                                        .repeatForever(autoreverses: false)
                                    ) {
                                        gearRotation = 360
                                    }
                                }
                            Image("ConductorApp")
                                .resizable()
                                .scaledToFit()
                                .frame(width: 128, height: 128)
                                .foregroundStyle(.tint)
                        }
                        Text("Onboarding.Description")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init())
                }
                .listSectionSpacing(.zero)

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
            }
            .navigationTitle("Onboarding.Title")
            .toolbarTitleDisplayMode(.inline)
        }
    }
}
