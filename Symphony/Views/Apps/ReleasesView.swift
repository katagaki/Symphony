import SwiftUI

struct ReleasesView: View {
    @Environment(AuthenticationManager.self) private var auth
    let app: CiApp
    @State private var demoNotes: [String: [StoreNotes]] = [:]
    @State private var versions: [StoreVersion] = []
    @State private var error: String?
    @State private var builds: [StoreBuild] = []
    @State private var buildError: String?
    @State private var creating = false
    @State private var loading = true

    var body: some View {
        List {
            Section(app.attributes.name) {
                NavigationLink {
                    StoreBuildsView(app: app, builds: $builds, load: loadBuilds, error: $buildError)
                } label: {
                    Label("Uploaded Builds", systemImage: "shippingbox")
                }
                .disabled(loading)
                Button("New Draft", systemImage: "plus") { creating = true }
                    .disabled(loading || error != nil)
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
                ForEach($versions) { $version in
                    NavigationLink {
                        VersionNotes(app: app, version: $version, builds: builds, buildError: buildError, demoNotes: $demoNotes)
                    } label: {
                        VStack(alignment: .leading) {
                            Text("\(platformName(version.attributes.platform))  \(version.attributes.versionString)")
                            version.stateLabel
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Releases")
        .task { if loading { await load() } }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            DraftForm(app: app) { versions.insert($0, at: 0) }
        }
    }

    private func platformName(_ platform: String) -> String {
        ["IOS": "iOS", "MAC_OS": "macOS", "TV_OS": "tvOS", "VISION_OS": "visionOS"][platform] ?? platform
    }

    private func loadBuilds() async {
        buildError = nil
        if auth.isDemoMode {
            guard builds.isEmpty else { return }
            builds = ["45", "44", "43", "42"].map { number in
                .init(id: number, attributes: .init(version: number, processingState: number == "45" ? "PROCESSING" : "VALID",
                    expired: false, buildAudienceType: number == "43" ? "INTERNAL_ONLY" : "APP_STORE_ELIGIBLE",
                    uploadedDate: "2026-11-20T10:00:00Z", expirationDate: "2027-02-18T10:00:00Z"),
                    train: .init(version: number == "42" ? "1.1" : "1.2", platform: "IOS"))
            }
        } else {
            do { builds = try await auth.api?.storeBuilds(appID: app.id) ?? [] }
            catch { buildError = error.localizedDescription }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        error = nil
        if auth.isDemoMode {
            if versions.isEmpty {
                versions = [.init(id: "demo", attributes: .init(platform: "IOS", versionString: "1.2",
                                                                appVersionState: "PREPARE_FOR_SUBMISSION")),
                            .init(id: "approved", attributes: .init(platform: "IOS", versionString: "1.1",
                                appVersionState: "PENDING_DEVELOPER_RELEASE", releaseType: "MANUAL"),
                                relationships: .init(build: .init(data: .init(type: "builds", id: "42"))))]
            }
        } else {
            do { versions = try await auth.api?.versions(appID: app.id) ?? [] }
            catch { self.error = error.localizedDescription }
        }
        await loadBuilds()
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
    let app: CiApp
    @Binding var version: StoreVersion
    let builds: [StoreBuild]
    let buildError: String?
    @State private var saving = false
    @Binding var demoNotes: [String: [StoreNotes]]
    @State private var notes: [StoreNotes] = []
    @State private var error: String?
    @State private var loading = true

    var body: some View {
        List {
            if let buildError { Text(buildError).foregroundStyle(.red) }
            ReleaseSettings(app: app, version: $version, builds: builds, saving: $saving)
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
                    .disabled(!version.editable)
                }
            }
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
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
