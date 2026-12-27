import SwiftUI

struct LocalizationEditor: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let version: StoreVersion
    let original: StoreNotes?
    let available: [String]
    let hasPreviousRelease: Bool
    let saved: (StoreNotes) -> Void
    @State private var draft: StoreNotes.Attributes
    @State private var saving = false
    @State private var error: String?
    @State private var discarding = false

    static let locales = [
        "ar-SA", "bn-BD", "ca", "cs", "da", "de-DE", "el", "en-AU", "en-CA", "en-GB", "en-US", "es-ES",
        "es-MX", "fi", "fr-CA", "fr-FR", "gu-IN", "he", "hi", "hr", "hu", "id", "it", "ja", "kn-IN",
        "ko", "ml-IN", "mr-IN", "ms", "nl-NL", "no", "or-IN", "pa-IN", "pl", "pt-BR", "pt-PT", "ro",
        "ru", "sk", "sl-SI", "sv", "ta-IN", "te-IN", "th", "tr", "uk", "ur-PK", "vi", "zh-Hans", "zh-Hant"
    ]

    static func language(_ code: String) -> String {
        Locale.current.localizedString(forIdentifier: code) ?? code
    }

    init(version: StoreVersion, original: StoreNotes?, available: [String], hasPreviousRelease: Bool,
         saved: @escaping (StoreNotes) -> Void) {
        self.version = version
        self.original = original
        self.available = available
        self.hasPreviousRelease = hasPreviousRelease
        self.saved = saved
        let preferred = Bundle.preferredLocalizations(from: available).first
        _draft = State(initialValue: original?.attributes ?? .init(locale: preferred ?? available.first ?? ""))
    }

    private var changed: Bool {
        if let original { return draft.fields != original.attributes.fields }
        return draft.fields.values.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var valid: Bool {
        !draft.locale.isEmpty && (draft.whatsNew?.count ?? 0) <= 4000 &&
        (draft.description?.count ?? 0) <= 4000 && (draft.promotionalText?.count ?? 0) <= 170 &&
        (draft.keywords?.utf8.count ?? 0) <= 100 && validURL(draft.supportUrl) && validURL(draft.marketingUrl)
    }

    private func validURL(_ value: String?) -> Bool {
        guard let value, !value.isEmpty else { return true }
        guard let url = URL(string: value, encodingInvalidCharacters: false),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme) else { return false }
        return url.host?.isEmpty == false
    }

    private func binding(_ key: WritableKeyPath<StoreNotes.Attributes, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: key] ?? "" }, set: { draft[keyPath: key] = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                if original == nil {
                    Picker("Language", selection: $draft.locale) {
                        ForEach(available, id: \.self) { code in Text(Self.language(code)).tag(code) }
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                if hasPreviousRelease || original?.attributes.whatsNew?.isEmpty == false {
                    field("Release Notes", \.whatsNew, limit: 4000, lines: 6)
                } else if version.editable {
                    Text("Release notes are available starting with the second version.")
                        .font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
                field("Promotional Text", \.promotionalText, limit: 170, lines: 2)
                field("Description", \.description, limit: 4000, lines: 5)
                field("Keywords", \.keywords, limit: 100, lines: 2, bytes: true)
                link("Support URL", \.supportUrl)
                link("Marketing URL", \.marketingUrl)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(original == nil ? String(localized: "Add Language") : Self.language(draft.locale))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if version.editable {
                    Button(role: .cancel) {
                        if changed { discarding = true } else { dismiss() }
                    }
                    if saving { ProgressView() }
                    else {
                        Button(role: .confirm) { Task { await save() } }
                            .disabled(!valid || !changed)
                    }
                } else {
                    Button(role: .close) { dismiss() }
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving || changed)
            .alert("Discard changes?", isPresented: $discarding) {
                Button("Discard", role: .destructive) { dismiss() }
                Button(role: .cancel) {}
            }
        }
    }

    private func field(_ title: LocalizedStringKey, _ key: WritableKeyPath<StoreNotes.Attributes, String?>,
                       limit: Int, lines: Int, bytes: Bool = false) -> some View {
        let value = draft[keyPath: key] ?? ""
        let count = bytes ? value.utf8.count : value.count
        return Section {
            if version.editable {
                TextField(title, text: binding(key), prompt: Text(""), axis: .vertical)
                    .lineLimit(lines...12)
                    .labelsHidden()
            } else {
                Text(value.isEmpty ? "—" : value).textSelection(.enabled)
            }
        } header: {
            Text(title)
        } footer: {
            if version.editable {
                HStack {
                    Spacer()
                    if bytes { Text("\(count) / \(limit) bytes") }
                    else { Text(verbatim: "\(count) / \(limit)") }
                }
                .monospacedDigit()
                .foregroundStyle(count > limit ? Color.red : Color.secondary)
            }
        }
    }

    private func link(_ title: LocalizedStringKey, _ key: WritableKeyPath<StoreNotes.Attributes, String?>) -> some View {
        Section {
            if version.editable {
                TextField("https://", text: binding(key))
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } else {
                Text(draft[keyPath: key] ?? "—").textSelection(.enabled)
            }
        } header: {
            Text(title)
        } footer: {
            if version.editable && !validURL(draft[keyPath: key]) { Text("Enter a valid HTTP or HTTPS URL.").foregroundStyle(.red) }
        }
    }

    private func save() async {
        guard version.editable, !saving, valid, changed else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            if auth.isDemoMode {
                saved(.init(id: original?.id ?? draft.locale, attributes: draft))
            } else {
                guard let api = auth.api else { throw URLError(.userAuthenticationRequired) }
                saved(try await api.saveLocalization(versionID: version.id, original: original, attributes: draft))
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
