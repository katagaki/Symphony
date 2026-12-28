import SwiftUI

struct PlayEdit: Decodable {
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

@Observable
final class PlayPublishingSession {
    var app: PlayApp?
    var account: PlayAccount?
    var edit: PlayEdit?
    var tracks: [Tracks.Track] = []
    var busy = false
    var message: String?
    var locked: Bool { app != nil }

    func endEdit() {
        app = nil
        account = nil
        edit = nil
        tracks = []
        busy = false
    }

    func report(_ error: Error) {
        message = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.")
    }
}

struct PlayView: View {
    let demo: Bool
    @Binding var selection: PlayApp?
    @Environment(PlayAuthorization.self) private var authorization
    @Environment(PlayPublishingSession.self) private var session

    var body: some View {
        if demo || authorization.signedIn {
            PlayBrowser(authorization: demo ? nil : authorization, locked: session.locked, selection: $selection)
        } else if authorization.loading {
            ProgressView()
        } else {
            NavigationStack {
                PlaySignInView()
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) { AccountsButton() }
                    }
            }
        }
    }
}

struct PlayDetailView: View {
    let app: PlayApp
    @Environment(PlayAuthorization.self) private var authorization
    @Environment(PlayPublishingSession.self) private var session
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

    private var package: String { app.packageName }

    private func client(for account: PlayAccount) async throws -> ProviderClient {
        guard session.account === account else { throw CancellationError() }
        let credential = try await account.token()
        let base = "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/\(package)/edits"
        return .init(base: base, token: credential, playAccount: account)
    }

    var body: some View {
        List {
            PlayAppHeader(app: app, demo: false)
            PlayTrackPicker(selection: $selection)
            if !session.locked {
                if PlayAuthorization.configured {
                    ServingTracks(app: app, authorization: authorization, selection: selection)
                }
                Button("Manage Releases") {
                    if confirmEdit {
                        opening = true
                    } else {
                        Task { await load() }
                    }
                }
            }
            trackSections
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if !session.locked { session.message = nil }
        }
        .navigationBarBackButtonHidden(session.locked)
        .disabled(session.busy || authorization.loading)
        .alert("Open a publishing edit?", isPresented: $opening) {
            Button("Open Edit") { Task { await load() } }
            Button("Open and Don’t Ask Again") {
                confirmEdit = false
                Task { await load() }
            }
            Button(role: .cancel) {}
        } message: {
            let warning = String(
                localized: "This replaces any uncommitted edit for this package under the same Google account."
            )
            Text(verbatim: package + "\n\n" + warning)
        }
        .sheet(isPresented: $showingBuilds) {
            if let edit = session.edit, let account = session.account {
                PlayBuilds(package: package, edit: edit.id, tracks: session.tracks, selection: selection,
                           client: { try await client(for: account) }, finished: { result in
                    guard session.account === account, session.edit?.id == edit.id else { return }
                    showingBuilds = false
                    session.endEdit()
                    session.message = result
                })
            }
        }
        .alert(item: $change) { selected in
            Alert(title: Text(selected.action),
                  message: Text("\(package) · \(selected.track.track) · " +
                                (selected.track.releases?[selected.index].name ?? "")),
                  primaryButton: .destructive(Text("Commit Change")) { Task { await commit(selected) } },
                  secondaryButton: .cancel())
        }
    }

    @ViewBuilder private var trackSections: some View {
        if session.edit != nil {
            Section(package) {
                Button("Uploaded Builds", systemImage: "shippingbox") { showingBuilds = true }
                Button("Close Edit") { Task { await close() } }
                if !session.busy && !session.tracks.contains(where: { PlayTrack($0.track) == selection }) {
                    Text("No releases")
                }
            }
        }
        if session.busy { ProgressView() }
        if let message = session.message { Text(message) }
        ForEach(session.tracks.filter { PlayTrack($0.track) == selection }, id: \.track) { track in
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
        guard !session.locked, let account = authorization.selected else { return }
        session.app = app
        session.account = account
        session.busy = true
        defer {
            if session.account === account {
                session.busy = false
                if session.edit == nil { session.endEdit() }
            }
        }
        session.message = nil
        do {
            let client = try await client(for: account)
            let data = try await client.request("", method: "POST", body: Data("{}".utf8))
            let created = try JSONDecoder().decode(PlayEdit.self, from: data)
            session.edit = created
            Task { [package] in
                await PlayIcons.shared.loadListing(package, client: client, edit: created.id)
            }
            let result: Tracks = try await client.get("/\(created.id)/tracks")
            session.tracks = result.tracks ?? []
        } catch {
            if session.account === account { session.report(error) }
        }
    }

    private func close() async {
        guard session.app == app, let account = session.account, let edit = session.edit, !session.busy else { return }
        session.busy = true
        session.message = nil
        do {
            _ = try await client(for: account).request("/\(edit.id)", method: "DELETE")
        } catch {
            if session.account === account { session.report(error) }
        }
        if session.account === account { session.endEdit() }
    }

    private func commit(_ change: Change) async {
        guard session.app == app, let account = session.account, let edit = session.edit, !session.busy else { return }
        session.busy = true
        defer { if session.account === account { session.endEdit() } }
        do {
            let client = try await client(for: account)
            var track = change.track
            let halt = track.releases?[change.index].status == "inProgress"
            track.releases?[change.index].status = halt ? "halted" : "inProgress"
            let name = track.track.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            _ = try await client.request("/\(edit.id)/tracks/\(name)", method: "PUT", body: JSONEncoder().encode(track))
            _ = try await client.request("/\(edit.id):commit", method: "POST")
            session.message = String(localized: "Change committed.")
        } catch {
            if session.account === account { session.report(error) }
        }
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
                    let action = release.status == "inProgress"
                        ? String(localized: "Halt Rollout") : String(localized: "Resume Rollout")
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
