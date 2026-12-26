import GoogleSignIn
import SwiftUI

private struct PlayEdit: Decodable {
    let id: String
}

struct Tracks: Decodable {
    let tracks: [Track]?
    struct Track: Codable {
        let track: String
        var releases: [Release]?
    }
    struct Release: Codable {
        let name: String?
        var versionCodes: [String]?
        var status: String
        let userFraction: Double?
        let releaseNotes: [Note]?
        let countryTargeting: Targeting?
        let inAppUpdatePriority: Int?
    }
    struct Note: Codable {
        let language: String
        let text: String?
    }
    struct Targeting: Codable {
        let countries: [String]?
        let includeRestOfWorld: Bool?
    }
}

struct PlayView: View {
    let demo: Bool
    @AppStorage("playPackage") private var package = ""
    @State private var token = ""
    @State private var restoring = true
    @State private var authorization = PlayAuthorization()
    @State private var edit: PlayEdit?
    @State private var tracks: [Tracks.Track] = []
    @State private var busy = false
    @State private var message: String?
    @State private var change: Change?
    @State private var selection = PlayTrack.production
    @AppStorage("confirmPlayEdit") private var confirmEdit = true
    @State private var showingBuilds = false
    @State private var opening = false

    private struct Change: Identifiable {
        let track: Tracks.Track
        let index: Int
        let action: String
        var id: String { track.track }
    }

    private func client() async throws -> ProviderClient {
        let credential = PlayAuthorization.configured ? try await authorization.token() : token
        return .init(base: "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/\(package)/edits", token: credential)
    }

    var body: some View {
        ZStack {
            if demo || authorization.user != nil {
                PlayBrowser(authorization: demo ? nil : authorization, locked: busy || edit != nil) { app in
                    if demo {
                        DemoPlayTracks(app: app)
                    } else {
                        List {
                            PlayAppHeader(app: app, demo: false)
                            PlayTrackPicker(selection: $selection)
                            if edit == nil && !busy {
                                ServingTracks(app: app, authorization: authorization, selection: selection)
                                    .id(app.id)
                                Button("Manage Releases") {
                                    package = app.packageName
                                    requestEdit()
                                }
                            }
                            trackSections
                        }
                        .contentMargins(.top, 0, for: .scrollContent)
                        .navigationBarTitleDisplayMode(.inline)
                        .onAppear {
                            if edit == nil {
                                selection = .production
                                message = nil
                            }
                        }
                        .navigationBarBackButtonHidden(busy || edit != nil)
                    }
                } disconnect: {
                    confirmEdit = true
                    authorization.signOut()
                    package = ""
                    message = nil
                }
            } else if PlayAuthorization.configured && (restoring || authorization.loading) {
                ProgressView()
            } else if PlayAuthorization.configured {
                SignInBanner(
                    image: "PlayStoreLogo",
                    title: "Google Play Console",
                    message: "Sign in to view releases and manage staged rollouts.",
                    error: authorization.error
                ) {
                    GoogleLoginButton(authorization: authorization)
                }
            } else {
                NavigationStack {
                    manualAccess
                        .navigationTitle("Google Play")
                }
            }
        }
        .disabled(busy || authorization.loading)
        .task {
            guard !demo, restoring else { return }
            await authorization.restore()
            restoring = false
        }
        .alert("Open a publishing edit?", isPresented: $opening) {
            Button("Open Edit") { Task { await load() } }
            Button("Open and Don’t Ask Again") {
                confirmEdit = false
                Task { await load() }
            }
            Button(role: .cancel) {}
        } message: {
            let warning = String(localized: "This replaces any uncommitted edit for this package under the same Google account.")
            Text(verbatim: package + "\n\n" + warning)
        }
        .sheet(isPresented: $showingBuilds) {
            if let edit {
                PlayBuilds(package: package, edit: edit.id, tracks: tracks, selection: selection, client: client, finished: { result in
                    showingBuilds = false
                    self.edit = nil
                    tracks = []
                    message = result
                })
            }
        }
        .alert(item: $change) { selected in
            Alert(title: Text(selected.action),
                  message: Text("\(package) · \(selected.track.track) · \(selected.track.releases?[selected.index].name ?? "")"),
                  primaryButton: .destructive(Text("Commit Change")) { Task { await commit(selected) } },
                  secondaryButton: .cancel())
        }
    }

    private func requestEdit() {
        if confirmEdit {
            opening = true
        } else {
            Task { await load() }
        }
    }

    private var manualAccess: some View {
        List {
            if edit == nil {
                Section {
                    TextField("Package name", text: $package)
                    SecureField("OAuth access token", text: $token)
                    Toggle("Confirm Before Editing", isOn: $confirmEdit)
                    Button("Open Edit") { requestEdit() }
                        .disabled(package.wholeMatch(of: /[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+/) == nil || token.isEmpty)
                } footer: {
                    Text("Google sign-in is not configured in this build. Use an androidpublisher access token.")
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if edit != nil { PlayTrackPicker(selection: $selection) }
            trackSections
        }
    }

    @ViewBuilder private var trackSections: some View {
        if edit != nil {
            Section(package) {
                Button("Uploaded Builds", systemImage: "shippingbox") { showingBuilds = true }
                Button("Close Edit") { Task { await close() } }
                if !busy && !tracks.contains(where: { PlayTrack($0.track) == selection }) { Text("No releases") }
            }
        }
        if busy { ProgressView() }
        if let message { Text(message) }
        ForEach(tracks.filter { PlayTrack($0.track) == selection }, id: \.track) { track in
            Section {
                let releases = track.releases ?? []
                if releases.isEmpty { Text("No releases").foregroundStyle(.secondary) }
                ForEach(releases.indices, id: \.self) { index in
                    ReleaseRow(release: releases[index]) { action in
                        change = Change(track: track, index: index, action: action)
                    }
                }
            } header: {
                if selection == .alpha && track.track != "alpha" { Text(track.track) }
            }
        }
    }

    private func load() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let client = try await client()
            let created = try JSONDecoder().decode(PlayEdit.self, from: await client.request("", method: "POST", body: Data("{}".utf8)))
            edit = created
            Task { [package] in
                await PlayIcons.shared.loadListing(package, client: client, edit: created.id)
            }
            let result: Tracks = try await client.get("/\(created.id)/tracks")
            tracks = result.tracks ?? []
        } catch { message = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.") }
    }

    private func close() async {
        guard let edit else { return }
        busy = true
        message = nil
        do { _ = try await client().request("/\(edit.id)", method: "DELETE") }
        catch { message = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.") }
        self.edit = nil
        tracks = []
        token = ""
        busy = false
    }

    private func commit(_ change: Change) async {
        guard let edit else { return }
        busy = true
        defer {
            busy = false
            self.edit = nil
            tracks = []
        }
        do {
            let client = try await client()
            var track = change.track
            let halt = track.releases?[change.index].status == "inProgress"
            track.releases?[change.index].status = halt ? "halted" : "inProgress"
            let name = track.track.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            _ = try await client.request("/\(edit.id)/tracks/\(name)", method: "PUT", body: JSONEncoder().encode(track))
            _ = try await client.request("/\(edit.id):commit", method: "POST")
            message = String(localized: "Change committed.")
        } catch { message = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.") }
    }
}

private struct ReleaseRow: View {
    let release: Tracks.Release
    let toggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(release.name ?? (release.versionCodes ?? []).joined(separator: ", ")).font(.headline)
            Group {
                switch release.status {
                case "inProgress": Text("Rolling out")
                case "halted": Text("Halted")
                case "completed": Text("Completed")
                case "draft": Text("Draft")
                default: Text(release.status)
                }
            }.foregroundStyle(.secondary)
            if let fraction = release.userFraction {
                ProgressView(value: fraction) { Text(fraction, format: .percent) }
                if release.status == "inProgress" || release.status == "halted" {
                    let action = release.status == "inProgress" ? String(localized: "Halt Rollout") : String(localized: "Resume Rollout")
                    Button(action) { toggle(action) }
                        .buttonStyle(.borderless)
                }
            }
            ForEach(release.releaseNotes ?? [], id: \.language) { note in
                DisclosureGroup(note.language) { Text(note.text ?? "") }
            }
        }
    }
}

struct DemoPlayTracks: View {
    let app: PlayApp
    @State private var selection = PlayTrack.production
    @State private var halted = false
    @State private var showingBuilds = false
    @State private var drafts: [PlayTrack: Int] = [:]

    var body: some View {
        List {
            PlayAppHeader(app: app, demo: true)
            PlayTrackPicker(selection: $selection)
            Button("Uploaded Builds", systemImage: "shippingbox") { showingBuilds = true }
            if let code = drafts[selection] {
                LabeledContent("Draft", value: String(code))
            }
            switch selection {
            case .production:
                ReleaseRow(release: .init(
                    name: "2.4.0 (124)", versionCodes: ["124"],
                    status: halted ? "halted" : "inProgress", userFraction: 0.35,
                    releaseNotes: [
                        .init(language: "en-US", text: "New widgets and faster launch times for \(app.name)."),
                        .init(language: "ja-JP", text: "ウィジェットを追加し、起動時間を短縮しました。")
                    ], countryTargeting: nil, inAppUpdatePriority: nil
                )) { _ in halted.toggle() }
            case .beta:
                ReleaseRow(release: .init(
                    name: "2.5.0 (130)", versionCodes: ["130"], status: "completed", userFraction: nil,
                    releaseNotes: [.init(language: "en-US", text: "Preview the new settings screen.")],
                    countryTargeting: nil, inAppUpdatePriority: nil
                )) { _ in }
            case .alpha, .internalTesting:
                let version = selection == .alpha ? "134" : "138"
                ReleaseRow(release: .init(
                    name: "2.6.0 (\(version))", versionCodes: [version], status: "completed", userFraction: nil,
                    releaseNotes: nil, countryTargeting: nil, inAppUpdatePriority: nil
                )) { _ in }
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle("")
        .sheet(isPresented: $showingBuilds) {
            PlayBuilds(package: app.packageName, edit: "", tracks: [], selection: selection, client: nil) { _ in
                showingBuilds = false
            } demoSave: { track, code in
                drafts[track] = code
            }
        }
    }
}
