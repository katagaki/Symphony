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
        let groups = Dictionary(grouping: $versions, by: \.wrappedValue.stage)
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
            }
            if let upcoming = groups[.upcoming] {
                versionSection(upcoming, title: upcoming.count == 1 ? "Upcoming Version" : "Upcoming Versions")
            }
            if let current = groups[.current] {
                versionSection(current, title: current.count == 1 ? "Current Version" : "Current Versions")
            }
            if let past = groups[.past] {
                versionSection(past, title: "Past Versions")
            }
        }
        .navigationTitle("Releases")
        .task { if loading { await load() } }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            DraftForm(app: app) { versions.insert($0, at: 0) }
        }
    }

    private func versionSection(_ items: [Binding<StoreVersion>], title: LocalizedStringKey) -> some View {
        Section(title) {
            ForEach(items) { $version in
                NavigationLink {
                    VersionNotes(app: app, version: $version, builds: builds, buildError: buildError,
                                 demoNotes: $demoNotes, hasPreviousRelease: hasPreviousRelease(version))
                } label: {
                    let platform = platformName(version.attributes.platform)
                    let name = Text(verbatim: "\(platform) \(version.attributes.versionString)")
                    if version.stage == .past {
                        name.accessibilityValue(version.stateLabel)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            name.font(.headline)
                            version.stateLabel
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func hasPreviousRelease(_ version: StoreVersion) -> Bool {
        versions.contains { other in
            other.id != version.id && other.attributes.platform == version.attributes.platform &&
            other.stage != .upcoming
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
                versions = [
                    .init(id: "demo", attributes: .init(platform: "IOS", versionString: "1.2",
                        appVersionState: "PREPARE_FOR_SUBMISSION")),
                    .init(id: "approved", attributes: .init(platform: "IOS", versionString: "1.1",
                        appVersionState: "PENDING_DEVELOPER_RELEASE", releaseType: "MANUAL"),
                        relationships: .init(build: .init(data: .init(type: "builds", id: "42")))),
                    .init(id: "current", attributes: .init(platform: "IOS", versionString: "1.0.1",
                        appVersionState: "READY_FOR_DISTRIBUTION")),
                    .init(id: "past", attributes: .init(platform: "IOS", versionString: "1.0",
                        appVersionState: "REPLACED_WITH_NEW_VERSION"))
                ]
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
    let hasPreviousRelease: Bool
    @State private var notes: [StoreNotes] = []
    @State private var editor: StoreNotes?
    @State private var adding = false
    @State private var error: String?
    @State private var loading = true

    private var availableLocales: [String] {
        LocalizationEditor.locales.filter { code in !notes.contains { $0.attributes.locale == code } }
    }

    var body: some View {
        List {
            if let buildError { Text(buildError).foregroundStyle(.red) }
            ReleaseSettings(app: app, version: $version, builds: builds, saving: $saving)
            Section("Release Notes and Metadata") {
                if loading { ProgressView() }
                else if let error {
                    Text(error).foregroundStyle(.red)
                    Button("Shared.Retry") { Task { await load() } }
                } else {
                    ForEach(notes) { note in
                        Button { editor = note } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(LocalizationEditor.language(note.attributes.locale)).font(.headline)
                                    Text(note.attributes.whatsNew ?? note.attributes.description ?? "—")
                                        .lineLimit(3).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: version.editable ? "pencil" : "doc.text").foregroundStyle(.secondary)
                            }
                        }
                        .tint(.primary)
                    }
                    if version.editable && !availableLocales.isEmpty {
                        Button("Add Language", systemImage: "plus") { adding = true }
                    } else if notes.isEmpty { Text("No localizations") }
                }
            }
        }
        .disabled(saving)
        .navigationBarBackButtonHidden(saving)
        .navigationTitle(version.attributes.versionString)
        .task { if loading { await load() } }
        .sheet(item: $editor) { note in
            localizationForm(note)
        }
        .sheet(isPresented: $adding) { localizationForm(nil) }
    }

    private func localizationForm(_ note: StoreNotes?) -> some View {
        LocalizationEditor(version: version, original: note, available: availableLocales,
                           hasPreviousRelease: hasPreviousRelease || auth.isDemoMode) { updated in
            if let index = notes.firstIndex(where: { $0.id == updated.id }) { notes[index] = updated }
            else { notes.append(updated) }
            if auth.isDemoMode { demoNotes[version.id] = notes }
        }
    }

    private func load() async {
        loading = true
        error = nil
        defer { loading = false }
        if auth.isDemoMode {
            notes = demoNotes[version.id] ?? [
                .init(id: "ja", attributes: .init(locale: "ja", whatsNew: "検索結果の表示を高速化しました。",
                    description: app.attributes.name, keywords: "検索,お気に入り")),
                .init(id: "en-US", attributes: .init(locale: "en-US", whatsNew: "Search results load faster.",
                    description: app.attributes.name, keywords: "search,favorites"))
            ]
        } else {
            do { notes = try await auth.api?.notes(versionID: version.id) ?? [] }
            catch { self.error = error.localizedDescription }
        }
    }
}
