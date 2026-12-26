import GoogleSignIn
import SwiftUI

private struct PlayEdit: Decodable {
    let id: String
}

private struct Tracks: Decodable {
    let tracks: [Track]?
    struct Track: Codable {
        let track: String
        var releases: [Release]?
    }
    struct Release: Codable {
        let name: String?
        let versionCodes: [String]?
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
    @AppStorage("playPackage") private var package = ""
    @State private var token = ""
    @State private var authorization = PlayAuthorization()
    @State private var edit: PlayEdit?
    @State private var tracks: [Tracks.Track] = []
    @State private var busy = false
    @State private var message: String?
    @State private var change: Change?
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
        NavigationStack {
            ZStack {
                if edit == nil, PlayAuthorization.configured, authorization.user == nil {
                    SignInBanner(
                        image: "PlayStoreLogo",
                        title: "Google Play Console",
                        message: "Sign in to view releases and manage staged rollouts.",
                        error: authorization.error
                    ) {
                        GoogleLoginButton(authorization: authorization)
                        if authorization.loading { ProgressView() }
                    }
                } else {
                    content
                }
            }
            .disabled(busy || authorization.loading)
            .task { await authorization.restore() }
            .navigationTitle("Google Play")
            .confirmationDialog("Open a publishing edit?", isPresented: $opening, titleVisibility: .visible) {
                Button("Open Edit") { Task { await load() } }
            } message: {
                Text(package)
                Text("This replaces any uncommitted edit for this package under the same Google account.")
            }
            .alert(item: $change) { selected in
                Alert(title: Text(selected.action),
                      message: Text("\(package) · \(selected.track.track) · \(selected.track.releases?[selected.index].name ?? "")"),
                      primaryButton: .destructive(Text("Commit Change")) { Task { await commit(selected) } },
                      secondaryButton: .cancel())
            }
        }
    }

    private var content: some View {
        List {
            if edit == nil {
                if PlayAuthorization.configured {
                    if let user = authorization.user {
                        Section {
                            Text(user.profile?.email ?? "Google Play")
                            Button("Disconnect", role: .destructive) {
                                authorization.signOut()
                                package = ""
                                message = nil
                            }
                        }
                        Section("Apps.Title") {
                            ForEach(authorization.apps, id: \.packageName) { app in
                                Button {
                                    package = app.packageName
                                    opening = true
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(app.displayName ?? app.packageName)
                                        Text(app.packageName).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            if authorization.apps.isEmpty && !authorization.loading {
                                Text("No accessible apps")
                                Button("Shared.Retry") { Task { await authorization.reload() } }
                            }
                        }
                    }
                    if authorization.loading { ProgressView() }
                    if let error = authorization.error { Text(error).foregroundStyle(.red) }
                } else {
                    Section {
                        TextField("Package name", text: $package)
                        SecureField("OAuth access token", text: $token)
                        Button("Load Tracks") { opening = true }
                            .disabled(package.wholeMatch(of: /[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+/) == nil || token.isEmpty)
                    } footer: {
                        Text("Google sign-in is not configured in this build. Use an androidpublisher access token.")
                    }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            } else {
                Section(package) {
                    Button("Close Edit") { Task { await close() } }
                    if tracks.isEmpty && !busy { Text("No tracks available") }
                }
            }
            if busy { ProgressView() }
            if let message { Text(message) }
            ForEach(tracks, id: \.track) { track in
                Section(track.track) {
                    let releases = track.releases ?? []
                    if releases.isEmpty { Text("No releases").foregroundStyle(.secondary) }
                    ForEach(releases.indices, id: \.self) { index in
                        ReleaseRow(release: releases[index]) { action in
                            change = Change(track: track, index: index, action: action)
                        }
                    }
                }
            }
        }
        .refreshable { if !busy && edit == nil { await authorization.reload() } }
    }

    private func load() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let client = try await client()
            let created = try JSONDecoder().decode(PlayEdit.self, from: await client.request("", method: "POST", body: Data("{}".utf8)))
            edit = created
            let result: Tracks = try await client.get("/\(created.id)/tracks")
            tracks = result.tracks ?? []
        } catch { message = error.localizedDescription }
    }

    private func close() async {
        guard let edit else { return }
        busy = true
        message = nil
        do { _ = try await client().request("/\(edit.id)", method: "DELETE") }
        catch { message = error.localizedDescription }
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
            message = String(localized: "Change committed. Reload tracks to check the release.")
        } catch { message = error.localizedDescription }
    }
}

private struct ReleaseRow: View {
    let release: Tracks.Release
    let toggle: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(release.name ?? (release.versionCodes ?? []).joined(separator: ", ")).font(.headline)
            Text(release.status).foregroundStyle(.secondary)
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
    let app: CiApp
    @State private var halted = false

    var body: some View {
        List {
            Section("production") {
                ReleaseRow(release: .init(
                    name: "2.4.0 (124)", versionCodes: ["124"],
                    status: halted ? "halted" : "inProgress", userFraction: 0.35,
                    releaseNotes: [
                        .init(language: "en-US", text: "New widgets and faster launch times for \(app.attributes.name)."),
                        .init(language: "ja-JP", text: "ウィジェットを追加し、起動時間を短縮しました。")
                    ], countryTargeting: nil, inAppUpdatePriority: nil
                )) { _ in halted.toggle() }
            }
            Section("beta") {
                ReleaseRow(release: .init(
                    name: "2.5.0 (130)", versionCodes: ["130"], status: "completed", userFraction: nil,
                    releaseNotes: [.init(language: "en-US", text: "Preview the new settings screen.")],
                    countryTargeting: nil, inAppUpdatePriority: nil
                )) { _ in }
            }
        }
        .navigationTitle(app.attributes.name)
        .navigationSubtitle("Demo Mode")
    }
}
