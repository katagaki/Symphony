import SwiftUI

struct AddAccountView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var draft = APIKeyDraft()
    @State private var validationError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Accounts.Name", text: $name)
                        .autocorrectionDisabled()
                } header: {
                    Text("Accounts.Name")
                } footer: {
                    Text("Accounts.NameFooter")
                }

                APIKeyFields(draft: $draft)

                if let validationError {
                    Section {
                        Label(validationError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Accounts.Add")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if authManager.isValidating {
                        ProgressView()
                    } else {
                        Button(role: .confirm) {
                            Task { await add() }
                        }
                        .disabled(!draft.isComplete)
                    }
                }
            }
        }
    }

    private func add() async {
        validationError = nil
        let didAdd = await authManager.addAccount(
            name: name,
            issuerID: draft.issuerID,
            keyID: draft.keyID,
            privateKey: draft.privateKey
        )
        if didAdd {
            dismiss()
        } else {
            validationError = authManager.validationError
        }
    }
}
