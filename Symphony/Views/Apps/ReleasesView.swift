import SwiftUI

struct ReleasesView: View {
    @Environment(AuthenticationManager.self) private var auth
    let app: CiApp
    @State private var demoNotes: [String: [StoreNotes]] = [:]
    @State private var versions: [StoreVersion] = []
    @State private var error: String?
    @State private var creating = false
    @State private var loading = true

    var body: some View {
        List {
            Section(app.attributes.name) {
                Button("New Draft", systemImage: "plus") { creating = true }
                    .disabled(loading || error != nil)
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
                ForEach(versions) { version in
                    NavigationLink {
                        VersionNotes(version: version, demoNotes: $demoNotes)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("\(platformName(version.attributes.platform))  \(version.attributes.versionString)")
                            Text((version.attributes.appVersionState ?? "").replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Releases")
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            DraftForm(app: app) { versions.insert($0, at: 0) }
        }
    }

    private func platformName(_ platform: String) -> String {
        ["IOS": "iOS", "MAC_OS": "macOS", "TV_OS": "tvOS", "VISION_OS": "visionOS"][platform] ?? platform
    }

    private func load() async {
        defer { loading = false }
        error = nil
        if auth.isDemoMode {
            if versions.isEmpty {
                versions = [.init(id: "demo", attributes: .init(platform: "IOS", versionString: "1.2",
                                                                appVersionState: "PREPARE_FOR_SUBMISSION"))]
            }
        } else {
            do { versions = try await auth.api?.versions(appID: app.id) ?? [] }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct DraftForm: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let app: CiApp
    let created: (StoreVersion) -> Void
    @State private var platform = "IOS"
    @State private var version = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Platform", selection: $platform) {
                        Text("iOS").tag("IOS")
                        Text("macOS").tag("MAC_OS")
                        Text("tvOS").tag("TV_OS")
                        Text("visionOS").tag("VISION_OS")
                    }
                    TextField("Version", text: $version).keyboardType(.numbersAndPunctuation)
                } header: { Text(app.attributes.name) } footer: {
                    Text("Creates a draft with manual release. Nothing is submitted for review.")
                }
                if saving { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("New Draft")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(role: .cancel) { dismiss() }
                Button(role: .confirm) {
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            if auth.isDemoMode {
                                created(.init(id: UUID().uuidString, attributes: .init(platform: platform,
                                    versionString: version, appVersionState: "PREPARE_FOR_SUBMISSION")))
                            } else if let api = auth.api {
                                created(try await api.draft(appID: app.id, platform: platform, version: version))
                            }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .disabled(version.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) == nil)
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
        }
    }
}

private struct VersionNotes: View {
    @Environment(AuthenticationManager.self) private var auth
    let version: StoreVersion
    @Binding var demoNotes: [String: [StoreNotes]]
    @State private var notes: [StoreNotes] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        List {
            Section("Release Notes") {
                if loading { ProgressView() }
                else if let error { Text(error).foregroundStyle(.red) }
                else if notes.isEmpty { Text("No localizations") }
                ForEach(notes.indices, id: \.self) { index in
                    let note = notes[index]
                    NavigationLink {
                        NotesEditor(note: note) {
                            notes[index] = $0
                            if auth.isDemoMode { demoNotes[version.id] = notes }
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(note.attributes.locale).font(.headline)
                            Text(note.attributes.whatsNew ?? "—").lineLimit(3).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(version.attributes.versionString)
        .task {
            guard loading else { return }
            defer { loading = false }
            if auth.isDemoMode {
                notes = demoNotes[version.id] ?? ["en-US", "ja"].map { .init(id: $0, attributes: .init(locale: $0, whatsNew: nil)) }
            } else {
                do { notes = try await auth.api?.notes(versionID: version.id) ?? [] }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}

private struct NotesEditor: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let note: StoreNotes
    let saved: (StoreNotes) -> Void
    @State private var text = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Release Notes") {
                TextEditor(text: $text).frame(minHeight: 240)
                Text("\(text.count) / 4000").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            if saving { ProgressView() }
        }
        .navigationTitle(note.attributes.locale)
        .onAppear { text = note.attributes.whatsNew ?? "" }
        .toolbar {
            Button(role: .confirm) {
                saving = true
                Task {
                    defer { saving = false }
                    do {
                        if auth.isDemoMode {
                            saved(.init(id: note.id, attributes: .init(locale: note.attributes.locale, whatsNew: text)))
                        } else if let api = auth.api {
                            saved(try await api.updateNotes(id: note.id, text: text))
                        }
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
            }
            .disabled(text.count > 4000 || text == (note.attributes.whatsNew ?? ""))
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
    }
}
