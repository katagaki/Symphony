import SwiftUI

struct StorePlatforms {
    private(set) var available: [AppBuild.Platform] = []
    var selected: AppBuild.Platform?

    mutating func update(_ supported: [AppBuild.Platform]) {
        available = AppBuild.Platform.allCases.filter(supported.contains)
        if let selected, available.contains(selected) { return }
        selected = available.first
    }
}

struct StorePlatformBar: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var platforms: StorePlatforms
    var loading = false

    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            if platforms.available.count > 1 {
                Picker("Platform", selection: $platforms.selected) {
                    ForEach(platforms.available, id: \.self) { platform in
                        Text(platform.displayName).tag(platform)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(loading)
                .padding(.horizontal, sizeClass == .regular ? 20 : 16)
                .padding(.vertical, 6)
            }
            content
                .contentMargins(.top, 12, for: .scrollContent)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}

struct ReleasesView: View {
    @Environment(AuthenticationManager.self) private var auth
    let app: CiApp
    @State private var platforms = StorePlatforms()
    @State private var demoNotes: [String: [StoreNotes]] = [:]
    @State private var versions: [StoreVersion] = []
    @State private var error: String?
    @State private var builds: [StoreBuild] = []
    @State private var buildError: String?
    @State private var creating = false
    @State private var loading = true

    var body: some View {
        List {
            Section {
                NavigationLink {
                    StoreBuildsView(app: app, platforms: $platforms, builds: $builds,
                                    load: loadBuilds, error: $buildError)
                } label: {
                    Label("Uploaded Builds", systemImage: "shippingbox")
                }
                .disabled(loading)
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
            } footer: {
                if platforms.selected == nil && !loading && error == nil {
                    Text("No releases")
                }
            }
            if let platform = platforms.selected {
                versionSections(for: platform)
            }
        }
        .listSectionSpacing(4)
        .modifier(StorePlatformBar(platforms: $platforms, loading: loading))
        .navigationTitle("Releases")
        .navigationSubtitle(Text(verbatim: app.attributes.name))
        .task { if loading { await load() } }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            if let platform = platforms.selected {
                DraftForm(app: app, platform: platform) { versions.insert($0, at: 0) }
            }
        }
    }

    @ViewBuilder
    private func versionSections(for platform: AppBuild.Platform) -> some View {
        let selected = $versions.filter { $0.wrappedValue.platform == platform }
        let groups = Dictionary(grouping: selected, by: \.wrappedValue.stage)
        if let upcoming = groups[.upcoming]?.first {
            Section("Upcoming Version") { versionLink(upcoming) }
        } else if !loading && error == nil {
            Section("Upcoming Version") {
                Button("New Draft", systemImage: "plus") { creating = true }
            }
        }
        if let current = groups[.current]?.first {
            Section("Current Version") { versionLink(current) }
        }
        if let past = groups[.past] {
            Section("Past Versions") {
                ForEach(past) { versionLink($0) }
            }
        }
    }

    private func versionLink(_ version: Binding<StoreVersion>) -> some View {
        let item = version.wrappedValue
        return NavigationLink {
            VersionNotes(app: app, version: version, builds: builds, buildError: buildError,
                         demoNotes: $demoNotes, hasPreviousRelease: hasPreviousRelease(item))
        } label: {
            let name = Text(verbatim: item.attributes.versionString)
            if item.stage == .past {
                name.accessibilityValue(item.stateLabel)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    name.font(.headline)
                    item.stateLabel.font(.subheadline).foregroundStyle(.secondary)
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

    private func loadBuilds() async {
        buildError = nil
        if auth.isDemoMode {
            if builds.isEmpty { builds = DemoData.storeBuilds }
        } else {
            do { builds = try await auth.api?.storeBuilds(appID: app.id) ?? [] } catch {
                buildError = error.localizedDescription
            }
        }
        if versions.isEmpty {
            platforms.update(builds.compactMap(\.platform))
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        error = nil
        if auth.isDemoMode {
            if versions.isEmpty { versions = DemoData.storeVersions }
        } else {
            do {
                let fetched = try await auth.api?.versions(appID: app.id) ?? []
                versions = fetched.sorted {
                    $0.attributes.versionString
                        .compare($1.attributes.versionString, options: .numeric) == .orderedDescending
                }
            } catch {
                self.error = error.localizedDescription
            }
        }
        if !versions.isEmpty {
            platforms.update(versions.compactMap(\.platform))
        }
        await loadBuilds()
    }
}

private struct DraftForm: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let app: CiApp
    let platform: AppBuild.Platform
    let created: (StoreVersion) -> Void
    @State private var version = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Platform", value: platform.displayName)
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
                    guard !saving else { return }
                    saving = true
                    Task {
                        defer { saving = false }
                        do {
                            if auth.isDemoMode {
                                created(.init(id: UUID().uuidString, attributes: .init(platform: platform.rawValue,
                                    versionString: version, appVersionState: "PREPARE_FOR_SUBMISSION")))
                            } else if let api = auth.api {
                                created(try await api.draft(appID: app.id, platform: platform.rawValue,
                                                            version: version))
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
