import SwiftUI

extension EnvironmentValues {
    @Entry var accountsPresented: Binding<Bool> = .constant(false)
    @Entry var signInService: Binding<ServiceTab?> = .constant(nil)
}

struct AccountsButton: View {
    @Environment(PlayPublishingSession.self) private var publishing
    @Environment(\.accountsPresented) private var accountsPresented

    var body: some View {
        Button("Accounts.Title", systemImage: "person.crop.circle") { accountsPresented.wrappedValue = true }
            .labelStyle(.iconOnly)
            .disabled(publishing.locked)
    }
}

struct ServiceLabel: View {
    let service: ServiceTab
    var title: String?

    var body: some View {
        HStack(spacing: 8) {
            Image(decorative: service.image)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 18)
            Text(title ?? service.rawValue)
        }
    }
}

struct SignInLink: View {
    let service: ServiceTab
    @Environment(\.signInService) private var signInService

    var body: some View {
        Button("Sign In…", systemImage: "person.crop.circle.badge.plus") {
            signInService.wrappedValue = service
        }
        .accessibilityHint(Text(service.rawValue))
    }
}

struct SignInPresenter: ViewModifier {
    @State private var service: ServiceTab?

    func body(content: Content) -> some View {
        content
            .environment(\.signInService, $service)
            .sheet(item: $service) { SignInSheet(service: $0) }
    }
}

private struct SignInSheet: View {
    let service: ServiceTab
    @Environment(\.dismiss) private var dismiss
    @Environment(PlayAuthorization.self) private var play
    @Environment(GitHubAccount.self) private var gitHub

    var body: some View {
        if service == .appStore {
            AppStoreSetupSheet()
        } else {
            NavigationStack {
                Group {
                    if service == .googlePlay {
                        PlaySignInView()
                    } else {
                        GitHubSignInView()
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .close) { dismiss() }
                    }
                }
            }
            .onChange(of: service == .googlePlay ? play.selectedID : gitHub.selectedID) {
                dismiss()
            }
        }
    }
}
