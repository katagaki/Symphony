import SwiftUI
import UniformTypeIdentifiers

struct APIKeyDraft {
    var issuerID = ""
    var keyID = ""
    var privateKey = ""

    var isComplete: Bool {
        !issuerID.trimmingCharacters(in: .whitespaces).isEmpty
            && !keyID.trimmingCharacters(in: .whitespaces).isEmpty
            && !privateKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// The form sections for an App Store Connect API key, shared by onboarding and Add Account.
struct APIKeyFields: View {
    @Binding var draft: APIKeyDraft
    @State private var showFilePicker = false
    @State private var importError: String?

    var body: some View {
        Section {
            TextField("Onboarding.IssuerID", text: $draft.issuerID)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField("Onboarding.KeyID", text: $draft.keyID)
                .textContentType(.none)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
        } header: {
            Text("Onboarding.APIKeyInfo")
        } footer: {
            Text("Onboarding.APIKeyInfoFooter")
        }

        Section {
            TextEditor(text: $draft.privateKey)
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
            draft.privateKey = try String(contentsOf: url, encoding: .utf8)
            importError = nil
        } catch {
            importError = error.localizedDescription
        }
    }
}
