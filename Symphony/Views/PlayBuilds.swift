import SwiftUI
import UniformTypeIdentifiers

private struct PlayArtifact: Decodable {
    let versionCode: Int
}

private struct PlayBundles: Decodable { let bundles: [PlayArtifact]? }
private struct PlayAPKs: Decodable { let apks: [PlayArtifact]? }

extension Tracks.Track {
    func addingToDraft(_ code: Int) -> Self {
        var updated = self
        var items = releases ?? []
        if let index = items.firstIndex(where: { $0.status == "draft" }) {
            var codes = items[index].versionCodes ?? []
            if !codes.contains(String(code)) { codes.append(String(code)) }
            items[index].versionCodes = codes
        } else {
            items.append(.init(name: nil, versionCodes: [String(code)], status: "draft", userFraction: nil,
                               releaseNotes: nil, countryTargeting: nil, inAppUpdatePriority: nil))
        }
        updated.releases = items
        return updated
    }
}

struct PlayBuilds: View {
    let package: String
    let edit: String
    let tracks: [Tracks.Track]
    let selection: PlayTrack
    let client: (() async throws -> ProviderClient)?
    let finished: (String?) -> Void
    var demoSave: ((PlayTrack, Int) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var builds: [Int: String] = [:]
    @State private var selected: Int?
    @State private var file: URL?
    @State private var target = ""
    @State private var importing = false
    @State private var confirming = false
    @State private var busy = false
    @State private var error: String?

    private var destinations: [String] {
        client == nil ? ["production", "beta", "alpha", "internal"] : tracks.map(\.track).sorted()
    }

    private var track: Tracks.Track? { tracks.first { $0.track == target } }

    private var alreadyAssigned: Bool {
        guard let selected else { return false }
        return track?.releases?.contains { $0.versionCodes?.contains(String(selected)) == true } == true
    }

    private func title(_ name: String) -> Text {
        ["production", "beta", "alpha", "internal"].contains(name) ? Text(PlayTrack(name).title) : Text(verbatim: name)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Track", selection: $target) {
                        ForEach(destinations, id: \.self) { name in title(name).tag(name) }
                        if file != nil || destinations.isEmpty { Text("Upload only").tag("") }
                    }
                    if client != nil {
                        Button("Choose AAB or APK", systemImage: "doc.badge.plus") { importing = true }
                        if let file { Text(file.lastPathComponent).font(.callout) }
                    }
                } header: { Text(package) } footer: {
                    if alreadyAssigned { Text("This build is already on this track.") }
                    else if !target.isEmpty { Text("Adds the build to a draft without starting a rollout.") }
                }
                if busy { ProgressView() }
                if let error {
                    Text(error).foregroundStyle(.red)
                    Button("Shared.Retry") { Task { await load() } }
                }
                Section("Uploaded Builds") {
                    if builds.isEmpty && !busy && error == nil { Text("No uploaded builds") }
                    ForEach(builds.keys.sorted(by: >), id: \.self) { code in
                        Button {
                            selected = code
                            file = nil
                            if target.isEmpty { target = destinations.first ?? "" }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(verbatim: "\(builds[code] ?? "") · \(code)").font(.headline)
                                    ForEach(tracks.filter { item in
                                        item.releases?.contains { $0.versionCodes?.contains(String(code)) == true } == true
                                    }, id: \.track) { item in
                                        title(item.track).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                if selected == code { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }
                        .tint(.primary)
                    }
                }
            }
            .navigationTitle("Uploaded Builds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(role: .close) { dismiss() }
                Button(role: .confirm) { confirming = true }
                    .disabled(alreadyAssigned || (file == nil && (selected == nil || target.isEmpty)))
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .task {
                target = destinations.first { PlayTrack($0) == selection } ?? destinations.first ?? ""
                await load()
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                do {
                    let url = try result.get()
                    guard ["aab", "apk"].contains(url.pathExtension.lowercased()) else {
                        error = String(localized: "Choose an AAB or APK file.")
                        return
                    }
                    file = url
                    selected = nil
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
            .alert(LocalizedStringKey(target.isEmpty ? "Upload build?" : "Add build to draft?"), isPresented: $confirming) {
                Button("Commit Change") { Task { await save() } }
                Button(role: .cancel) {}
            } message: {
                Text(verbatim: [package, target, file?.lastPathComponent ?? selected.map(String.init) ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: "\n"))
            }
        }
    }

    private func load() async {
        guard let client else {
            builds = [141: "AAB", 138: "AAB", 134: "APK", 130: "AAB", 124: "AAB"]
            return
        }
        busy = true
        defer { busy = false }
        error = nil
        do {
            let api = try await client()
            let bundles: PlayBundles = try await api.get("/\(edit)/bundles")
            let apks: PlayAPKs = try await api.get("/\(edit)/apks")
            var result = [Int: String]()
            for item in apks.apks ?? [] { result[item.versionCode] = "APK" }
            for item in bundles.bundles ?? [] { result[item.versionCode] = "AAB" }
            builds = result
        } catch { self.error = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.") }
    }

    private func save() async {
        guard !busy, !alreadyAssigned else { return }
        guard let client else {
            if let selected { demoSave?(PlayTrack(target), selected) }
            finished(nil)
            return
        }
        busy = true
        defer { busy = false }
        do {
            let api = try await client()
            let code: Int
            if let file {
                let scoped = file.startAccessingSecurityScopedResource()
                defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                let data = try await api.uploadPlayBuild(file: file, edit: edit)
                code = try JSONDecoder().decode(PlayArtifact.self, from: data).versionCode
            } else if let selected { code = selected }
            else { return }
            if !target.isEmpty {
                guard let track, let name = target.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
                else { throw URLError(.badURL) }
                let body = try JSONEncoder().encode(track.addingToDraft(code))
                _ = try await api.request("/\(edit)/tracks/\(name)", method: "PUT", body: body)
            }
            _ = try await api.request("/\(edit):commit", method: "POST")
            finished(String(localized: "Change committed."))
        } catch {
            finished(ProviderClient.message(for: error, fallback: "Could not complete the Google Play request."))
        }
    }
}
