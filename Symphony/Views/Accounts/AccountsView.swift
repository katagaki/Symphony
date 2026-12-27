import SwiftUI

struct AccountsView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(PlayAuthorization.self) private var play
    @Environment(GitHubAccount.self) private var gitHub
    @Environment(\.dismiss) private var dismiss
    @AppStorage("confirmPlayEdit") private var confirmEdit = true
    @AppStorage("playPackage") private var package = ""
    @State private var showAddAccount = false
    @State private var showTeamID = false
    @State private var accountToRename: Account?
    @State private var renameText = ""
    @State private var signingOut: ServiceTab?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    appleAccounts
                } header: {
                    ServiceLabel(service: .appStore)
                } footer: {
                    if !authManager.isDemoMode && !authManager.accounts.isEmpty {
                        Text("Accounts.Footer")
                    }
                }
                Section {
                    if authManager.isDemoMode {
                        Text("Demo Mode")
                    } else if play.signedIn {
                        Text(play.accountName)
                        Toggle("Confirm Before Editing", isOn: $confirmEdit)
                        signOutButton(.googlePlay).disabled(play.loading)
                    } else if play.loading {
                        ProgressView()
                    } else {
                        SignInLink(service: .googlePlay).labelStyle(.titleOnly)
                    }
                } header: {
                    ServiceLabel(service: .googlePlay)
                }
                Section {
                    if authManager.isDemoMode || gitHub.signedIn {
                        Text(gitHub.login.map { "@" + $0 } ?? "GitHub")
                        if !authManager.isDemoMode {
                            signOutButton(.actions).disabled(gitHub.loading)
                        }
                    } else if gitHub.restoring {
                        ProgressView()
                    } else {
                        SignInLink(service: .actions).labelStyle(.titleOnly)
                    }
                } header: {
                    ServiceLabel(service: .actions)
                }
                if authManager.isDemoMode {
                    Section {
                        Button("Shared.ExitDemoMode", role: .destructive) {
                            dismiss()
                            authManager.signOut()
                        }
                    }
                }
            }
            .navigationTitle("Accounts.Title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) { dismiss() }
                }
            }
            .sheet(isPresented: $showAddAccount) { AddAccountView() }
            .sheet(isPresented: $showTeamID) { TeamIDView() }
            .alert("Accounts.Rename", isPresented: Binding(
                get: { accountToRename != nil },
                set: { if !$0 { accountToRename = nil } }
            )) {
                TextField("Accounts.Name", text: $renameText)
                Button(role: .cancel) { accountToRename = nil }
                Button(role: .confirm) {
                    if let account = accountToRename {
                        authManager.renameAccount(account, to: renameText)
                    }
                    accountToRename = nil
                }
            }
        }
    }

    @ViewBuilder private var appleAccounts: some View {
        if authManager.isDemoMode {
            if authManager.accounts.isEmpty {
                Text("Demo Mode")
            } else {
                ForEach(authManager.accounts) { account in
                    accountLabel(account)
                }
            }
        } else if authManager.accounts.isEmpty {
            SignInLink(service: .appStore).labelStyle(.titleOnly)
        } else {
            ForEach(authManager.accounts) { account in
                Button {
                    authManager.selectAccount(account)
                } label: {
                    accountLabel(account)
                }
                .tint(.primary)
                .swipeActions { deleteButton(account) }
                .contextMenu {
                    Button {
                        renameText = account.name
                        accountToRename = account
                    } label: {
                        Label("Accounts.Rename", systemImage: "pencil")
                    }
                    deleteButton(account)
                }
            }
            Button("Accounts.Add", systemImage: "plus") { showAddAccount = true }
            Button("TeamID.MenuItem", systemImage: "person.2.badge.key") { showTeamID = true }
            signOutButton(.appStore)
        }
    }

    private func accountLabel(_ account: Account) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(account.name).font(.headline)
                Text(account.keyID).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if account.id == authManager.selectedAccount?.id {
                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
            }
        }
    }

    private func deleteButton(_ account: Account) -> some View {
        Button(role: .destructive) {
            authManager.deleteAccount(account)
        } label: {
            Label("Shared.Delete", systemImage: "trash")
        }
    }

    private func signOutButton(_ service: ServiceTab) -> some View {
        Button("Shared.SignOut", role: .destructive) { signingOut = service }
            .confirmationDialog(Text(service.rawValue), isPresented: Binding(
                get: { signingOut == service },
                set: { if !$0 { signingOut = nil } }
            ), titleVisibility: .visible) {
                Button("Shared.SignOut", role: .destructive) {
                    switch service {
                    case .appStore: authManager.signOut()
                    case .googlePlay:
                        play.signOut()
                        confirmEdit = true
                        package = ""
                    case .actions: gitHub.disconnect()
                    }
                }
            } message: {
                if service == .appStore { Text("This removes all iOS accounts from this device.") }
            }
    }
}
