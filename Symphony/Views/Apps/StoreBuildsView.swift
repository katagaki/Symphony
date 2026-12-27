import SwiftUI

struct StoreBuildsView: View {
    @Environment(AuthenticationManager.self) private var auth
    let app: CiApp
    @Binding var platforms: StorePlatforms
    @Binding var builds: [StoreBuild]
    let load: () async -> Void
    @Binding var error: String?
    @State private var upload = false
    @State private var busy = false
    @State private var expiring: StoreBuild?
    @State private var search = ""
    @State private var uploaded: AppBuild.Platform?

    var body: some View {
        let results = builds.filter { search.isEmpty || $0.summary.localizedCaseInsensitiveContains(search) }
        let groups = Dictionary(grouping: results, by: \.platform)
        List {
            if !auth.isDemoMode && platforms.selected != nil {
                Button("Upload Build", systemImage: "square.and.arrow.up") { upload = true }
            }
            if let uploaded, uploaded == platforms.selected {
                Text("Upload complete. Refresh after Apple finishes processing.")
            }
            if busy { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            if let platform = platforms.selected, let selected = groups[platform] {
                buildRows(selected)
            } else if groups[nil] == nil && search.isEmpty && !busy && error == nil {
                Text("No uploaded builds").foregroundStyle(.secondary)
            }
            if let unknown = groups[nil] {
                Section("Unknown Platform") { buildRows(unknown) }
            }
        }
        .modifier(StorePlatformBar(platforms: $platforms))
        .navigationTitle("Uploaded Builds")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search)
        .disabled(busy)
        .navigationBarBackButtonHidden(busy)
        .refreshable { await load() }
        .sheet(isPresented: $upload) {
            StoreUploadView(app: app, platforms: platforms) { target in
                platforms.selected = target
                uploaded = target
            }
        }
        .alert("Expire this TestFlight build?", isPresented: Binding(get: { expiring != nil },
            set: { if !$0 { expiring = nil } }), presenting: expiring) { build in
            Button("Expire in TestFlight", role: .destructive) {
                Task {
                    busy = true
                    defer { busy = false }
                    do {
                        if !auth.isDemoMode {
                            guard let api = auth.api else { throw URLError(.userAuthenticationRequired) }
                            try await api.expireBuild(id: build.id)
                        }
                        if let index = builds.firstIndex(where: { $0.id == build.id }) { builds[index].attributes.expired = true }
                    } catch { self.error = error.localizedDescription }
                }
            }
            Button(role: .cancel) {}
        } message: { build in
            Text("\(build.summary)\nTesters will lose access. This cannot be undone.")
        }
    }

    private func buildRows(_ items: [StoreBuild]) -> some View {
        ForEach(items) { build in
            DisclosureGroup {
                if let date = build.attributes.uploadedDate {
                    LabeledContent("Uploaded", value: APIDate.displayText(date))
                }
                if let date = build.attributes.expirationDate {
                    LabeledContent("TestFlight expiration", value: APIDate.displayText(date))
                }
                if build.attributes.buildAudienceType == "INTERNAL_ONLY" { Text("Internal testing only") }
                if !build.attributes.expired && build.attributes.processingState == "VALID" {
                    Button("Expire in TestFlight", role: .destructive) { expiring = build }
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(build.summary).font(.headline)
                    build.stateLabel.font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }
}

extension StoreBuild {
    var summary: String {
        guard let train else { return attributes.version }
        return "\(platform?.displayName ?? train.platform) \(train.version) (\(attributes.version))"
    }

    var stateLabel: Text {
        if attributes.expired { return Text("Expired") }
        switch attributes.processingState {
        case "VALID": return Text("Processed")
        case "PROCESSING": return Text("Processing")
        case "FAILED", "INVALID": return Text("Processing failed")
        default: return Text(attributes.processingState)
        }
    }
}

struct ReleaseSettings: View {
    @Environment(AuthenticationManager.self) private var auth
    let app: CiApp
    @Binding var version: StoreVersion
    let builds: [StoreBuild]
    @Binding var saving: Bool
    @State private var selected = ""
    @State private var timing = ""
    @State private var releasing = false
    @State private var submitting = false
    @State private var error: String?

    private var current: String { version.relationships?.build?.data?.id ?? "" }
    private var options: [StoreBuild] { builds.filter { $0.eligible(for: version) || $0.id == current } }

    var body: some View {
        Section("Build and Release") {
            if version.editable {
                Picker("Build", selection: $selected) {
                    if current.isEmpty { Text("Select a build").tag("") }
                    else if !options.contains(where: { $0.id == current }) { Text("Current build").tag(current) }
                    ForEach(options) { build in Text(build.summary).tag(build.id) }
                }
                .disabled(options.isEmpty)
                if options.isEmpty { Text("No eligible builds for this version.").foregroundStyle(.secondary) }
                Picker("Release", selection: $timing) {
                    Text("Manual").tag("MANUAL")
                    Text("After approval").tag("AFTER_APPROVAL")
                    if version.attributes.releaseType == "SCHEDULED" { Text("Scheduled").tag("SCHEDULED") }
                }
                Button("Save Changes") { Task { await save(release: false) } }
                    .disabled(selected == current && timing == (version.attributes.releaseType ?? "MANUAL"))
            } else {
                if let build = options.first(where: { $0.id == current }) {
                    LabeledContent("Build", value: build.summary)
                }
                version.stateLabel
                if version.attributes.appVersionState == "PENDING_DEVELOPER_RELEASE" {
                    Button("Release Now") { releasing = true }
                }
            }
            if (version.editable || version.attributes.appVersionState == "READY_FOR_REVIEW") && !current.isEmpty {
                Button("Submit for Review") { submitting = true }
                    .disabled(selected != current || timing != (version.attributes.releaseType ?? "MANUAL"))
            }
            if saving { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .onAppear {
            selected = current
            timing = version.attributes.releaseType ?? "MANUAL"
        }
        .alert("Submit for Review?", isPresented: $submitting) {
            Button("Submit for Review") { Task { await submit() } }
            Button(role: .cancel) {}
        } message: {
            let summary = options.first(where: { $0.id == current })?.summary ?? version.attributes.versionString
            let policy = timing == "MANUAL" ? String(localized: "Manual") :
                timing == "SCHEDULED" ? String(localized: "Scheduled") : String(localized: "After approval")
            Text(verbatim: [app.attributes.name, summary, policy].joined(separator: "\n"))
        }
        .alert("Release on the App Store?", isPresented: $releasing) {
            Button("Release Now", role: .destructive) { Task { await save(release: true) } }
            Button(role: .cancel) {}
        } message: {
            Text(verbatim: "\(app.attributes.name) · \(version.summary)")
        }
    }

    private func submit() async {
        guard !saving else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            if !auth.isDemoMode {
                guard let api = auth.api else { throw URLError(.userAuthenticationRequired) }
                try await api.submitVersion(appID: app.id, version: version)
            }
            version.attributes.appVersionState = "WAITING_FOR_REVIEW"
        } catch { self.error = error.localizedDescription }
    }

    private func save(release: Bool) async {
        guard !saving else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            if release {
                if !auth.isDemoMode {
                    guard let api = auth.api else { throw URLError(.userAuthenticationRequired) }
                    try await api.releaseVersion(id: version.id)
                }
                version.attributes.appVersionState = "PROCESSING_FOR_DISTRIBUTION"
            } else {
                let build = selected == current || selected.isEmpty ? nil : selected
                let change = timing == (version.attributes.releaseType ?? "MANUAL") ? nil : timing
                if !auth.isDemoMode {
                    guard let api = auth.api else { throw URLError(.userAuthenticationRequired) }
                    try await api.updateVersion(id: version.id, buildID: build, releaseType: change)
                }
                if let build { version.relationships = .init(build: .init(data: .init(type: "builds", id: build))) }
                if let change { version.attributes.releaseType = change }
            }
        } catch { self.error = error.localizedDescription }
    }
}

extension StoreVersion {
    var summary: String {
        "\(platform?.displayName ?? attributes.platform) \(attributes.versionString)"
    }

    var stateLabel: Text {
        switch attributes.appVersionState {
        case "PREPARE_FOR_SUBMISSION": Text("Prepare for Submission")
        case "PENDING_DEVELOPER_RELEASE": Text("Pending Developer Release")
        case "PENDING_APPLE_RELEASE": Text("Pending Apple Release")
        case "READY_FOR_REVIEW": Text("Ready for Review")
        case "WAITING_FOR_REVIEW": Text("Waiting for Review")
        case "IN_REVIEW": Text("In Review")
        case "ACCEPTED": Text("Accepted")
        case "INVALID_BINARY": Text("Invalid Binary")
        case "REJECTED": Text("Rejected")
        case "METADATA_REJECTED": Text("Metadata Rejected")
        case "DEVELOPER_REJECTED": Text("Developer Rejected")
        case "PROCESSING_FOR_DISTRIBUTION": Text("Processing for Distribution")
        case "READY_FOR_DISTRIBUTION": Text("Ready for Distribution")
        case "REPLACED_WITH_NEW_VERSION": Text("Replaced with New Version")
        case "WAITING_FOR_EXPORT_COMPLIANCE": Text("Waiting for Export Compliance")
        default: Text(attributes.appVersionState ?? "—")
        }
    }
}
