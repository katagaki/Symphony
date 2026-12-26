import SwiftUI

struct ServiceAccountMenu<Options: View>: View {
    @Environment(AuthenticationManager.self) private var authManager
    let signOut: () -> Void
    @ViewBuilder let options: () -> Options

    var body: some View {
        Menu {
            if authManager.isDemoMode {
                Text("Demo Mode")
            } else {
                options()
            }
            Section {
                Button(role: .destructive) {
                    if authManager.isDemoMode {
                        authManager.signOut()
                    } else {
                        signOut()
                    }
                } label: {
                    if authManager.isDemoMode {
                        Label("Shared.ExitDemoMode", systemImage: "rectangle.portrait.and.arrow.right")
                    } else {
                        Label("Shared.SignOut", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
        } label: {
            Label("Accounts.Title", systemImage: "person.crop.circle")
                .labelStyle(.iconOnly)
        }
    }
}
