import SwiftUI
import UniformTypeIdentifiers

/// The form sections for an App Store Connect API key, shared by onboarding and Add Account.
struct APIKeyFields: View {
    @Binding var issuerID: String
    @Binding var keyID: String
    @Binding var privateKey: String
    @State private var showFilePicker = false
    @State private var importError: String?

    var body: some View {
        Section {
            TextField("Onboarding.IssuerID", text: $issuerID)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField("Onboarding.KeyID", text: $keyID)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        } header: {
            Text("Onboarding.APIKeyInfo")
        } footer: {
            Text("Onboarding.APIKeyInfoFooter")
        }

        Section {
            TextEditor(text: $privateKey)
                .font(.system(.caption, design: .monospaced))
                .frame(minHeight: 120)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            Button {
                showFilePicker = true
            } label: {
                Label("Onboarding.ImportFromFile", systemImage: "doc.fill")
            }
            .fileImporter(
                isPresented: $showFilePicker,
                allowedContentTypes: [
                    UTType(filenameExtension: "p8") ?? .plainText,
                    .plainText
                ],
                allowsMultipleSelection: false,
                onCompletion: importKey
            )

            if let importError {
                Label(importError, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Onboarding.PrivateKey")
        } footer: {
            Text("Onboarding.PrivateKeyFooter")
        }
    }

    private func importKey(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                throw CocoaError(.fileReadNoPermission)
            }
            defer { url.stopAccessingSecurityScopedResource() }
            privateKey = try String(contentsOf: url, encoding: .utf8)
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
    }
}
