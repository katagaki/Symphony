import SwiftUI

struct AccountsView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(PlayAuthorization.self) private var play
    @Environment(GitHubAccount.self) private var gitHub
    @Environment(\.dismiss) private var dismiss
    @Environment(\.signInService) private var signInService
    @AppStorage("confirmPlayEdit") private var confirmEdit = true
    @AppStorage("playPackage") private var package = ""
    @State private var showAddAccount = false
    @State private var showTeamID = false
    @State private var accountToRename: Account?
    @State private var renameText = ""
    @State private var signingOut: ServiceTab?
    @State private var showSaveError = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    appleAccounts
                } header: {
                    ServiceLabel(service: .appStore, title: title(.appStore))
                } footer: {
                    if !authManager.isDemoMode && !authManager.accounts.isEmpty {
                        Text("Accounts.Footer")
                    }
                }
                Section {
                    playAccounts
                } header: {
                    ServiceLabel(service: .googlePlay, title: title(.googlePlay))
                } footer: {
                    if !authManager.isDemoMode && !play.accounts.isEmpty {
                        Text("Accounts.Footer")
                    }
                }
                Section {
                    gitHubAccounts
                } header: {
                    ServiceLabel(service: .actions)
                } footer: {
                    if !authManager.isDemoMode && !gitHub.accounts.isEmpty {
                        Text("Accounts.Footer")
                    }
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
            .alert("Could not save the account changes. Try again.", isPresented: $showSaveError) {
                Button(role: .close) {}
            }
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
                    accountLabel(account.name, detail: account.keyID,
                                 selected: account.id == authManager.selectedAccount?.id)
                }
            }
        } else if authManager.accounts.isEmpty {
            SignInLink(service: .appStore).labelStyle(.titleOnly)
        } else {
            ForEach(authManager.accounts) { account in
                accountButton(account.name, detail: account.keyID, selected: account.id == authManager.selectedAccount?.id) {
                    authManager.selectAccount(account)
                } delete: {
                    authManager.deleteAccount(account)
                } menu: {
                    Button {
                        renameText = account.name
                        accountToRename = account
                    } label: {
                        Label("Accounts.Rename", systemImage: "pencil")
                    }
                }
            }
            Button("Accounts.Add", systemImage: "plus") { showAddAccount = true }
            Button("TeamID.MenuItem", systemImage: "person.2.badge.key") { showTeamID = true }
            signOutButton(.appStore)
        }
    }

    @ViewBuilder private var playAccounts: some View {
        if authManager.isDemoMode {
            Text("Demo Mode")
        } else if play.accounts.isEmpty {
            if play.loading {
                ProgressView()
            } else {
                SignInLink(service: .googlePlay).labelStyle(.titleOnly)
            }
        } else {
            ForEach(play.accounts) { account in
                accountButton(account.name, detail: account.detail, selected: account.id == play.selectedID) {
                    try play.select(account)
                } delete: {
                    try play.remove(account)
                    if play.accounts.isEmpty { resetPlayPreferences() }
                }
            }
            addButton(.googlePlay)
            Toggle("Confirm Before Editing", isOn: $confirmEdit)
            signOutButton(.googlePlay).disabled(play.loading)
        }
    }

    @ViewBuilder private var gitHubAccounts: some View {
        if authManager.isDemoMode {
            Text("Demo Mode")
        } else if gitHub.accounts.isEmpty {
            if gitHub.restoring {
                ProgressView()
            } else {
                SignInLink(service: .actions).labelStyle(.titleOnly)
            }
        } else {
            ForEach(gitHub.accounts) { account in
                accountButton(account.login.map { "@" + $0 } ?? "GitHub", detail: account.expired ? account.error : nil,
                              selected: account.id == gitHub.selectedID) {
                    try gitHub.select(account)
                } delete: {
                    try gitHub.remove(account)
                }
            }
            addButton(.actions)
            signOutButton(.actions).disabled(gitHub.loading)
        }
    }

    private func title(_ service: ServiceTab) -> String {
        switch service {
        case .appStore: "App Store Connect"
        case .googlePlay: "Google Play Developer"
        case .actions: service.rawValue
        }
    }

    private func resetPlayPreferences() {
        confirmEdit = true
        package = ""
    }

    private func addButton(_ service: ServiceTab) -> some View {
        Button("Accounts.Add", systemImage: "plus") { signInService.wrappedValue = service }
    }

    private func changeAccounts(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            showSaveError = true
        }
    }

    private func accountButton<Menu: View>(
        _ name: String, detail: String?, selected: Bool,
        select: @escaping () throws -> Void, delete: @escaping () throws -> Void,
        @ViewBuilder menu: () -> Menu = { EmptyView() }
    ) -> some View {
        Button { changeAccounts(select) } label: {
            accountLabel(name, detail: detail, selected: selected)
        }
        .tint(.primary)
        .swipeActions { deleteButton(delete) }
        .contextMenu {
            menu()
            deleteButton(delete)
        }
    }

    private func accountLabel(_ name: String, detail: String?, selected: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if selected {
                Image(systemName: "checkmark").foregroundStyle(.tint).fontWeight(.semibold)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func deleteButton(_ delete: @escaping () throws -> Void) -> some View {
        Button(role: .destructive) { changeAccounts(delete) } label: {
            Label("Shared.Delete", systemImage: "trash")
        }
    }

    private func signOutButton(_ service: ServiceTab) -> some View {
        Button("Shared.SignOut", role: .destructive) { signingOut = service }
            .confirmationDialog(Text(title(service)), isPresented: Binding(
                get: { signingOut == service },
                set: { if !$0 { signingOut = nil } }
            ), titleVisibility: .visible) {
                Button("Shared.SignOut", role: .destructive) {
                    changeAccounts {
                        switch service {
                        case .appStore: authManager.signOut()
                        case .googlePlay:
                            try play.signOutAll()
                            resetPlayPreferences()
                        case .actions: try gitHub.disconnectAll()
                        }
                    }
                }
            } message: {
                Text("This removes all \(title(service)) accounts from this device.")
            }
    }
}
