import SwiftUI

struct AddAccountView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var issuerID = ""
    @State private var keyID = ""
    @State private var privateKeyText = ""
    @State private var isValidating = false
    @State private var validationError: String?

    private var canConnect: Bool {
        !issuerID.trimmingCharacters(in: .whitespaces).isEmpty
            && !keyID.trimmingCharacters(in: .whitespaces).isEmpty
            && !privateKeyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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

                APIKeyFields(issuerID: $issuerID, keyID: $keyID, privateKey: $privateKeyText)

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
                    if isValidating {
                        ProgressView()
                    } else {
                        Button(role: .confirm) {
                            Task { await add() }
                        }
                        .disabled(!canConnect)
                    }
                }
            }
        }
    }

    private func add() async {
        isValidating = true
        validationError = nil
        let didAdd = await authManager.addAccount(
            name: name,
            issuerID: issuerID,
            keyID: keyID,
            privateKey: privateKeyText
        )
        isValidating = false
        if didAdd {
            dismiss()
        } else {
            validationError = authManager.validationError
        }
    }
}
