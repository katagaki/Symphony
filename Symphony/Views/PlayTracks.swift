import SwiftUI

enum PlayTrack: String, CaseIterable {
    case production, beta, alpha, internalTesting

    init(_ name: String) {
        switch name.lowercased() {
        case "production": self = .production
        case "beta", "open", "open_testing": self = .beta
        case "internal", "internal_testing", "internaltesting", "qa": self = .internalTesting
        default: self = .alpha
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .production: "Production"
        case .beta: "Beta"
        case .alpha: "Alpha"
        case .internalTesting: "Internal"
        }
    }
}

struct PlayTrackPicker: View {
    @Binding var selection: PlayTrack

    var body: some View {
        Picker("Track", selection: $selection) {
            ForEach(PlayTrack.allCases, id: \.self) { track in
                Text(track.title).tag(track)
            }
        }
        .pickerStyle(.segmented)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

struct ServingTracks: View {
    let app: PlayApp
    let authorization: PlayAuthorization
    let selection: PlayTrack

    private struct Report: Decodable {
        let tracks: [Track]?
        struct Track: Decodable {
            let displayName: String?
            let type: String?
            let servingReleases: [Release]?

            var category: PlayTrack {
                let kind = PlayTrack(type ?? "")
                return kind == .alpha ? PlayTrack(displayName ?? "") : kind
            }
        }
        struct Release: Decodable {
            let displayName: String?
            let versionCodes: [String]?
        }
    }

    @State private var report: Report?
    @State private var error: String?

    var body: some View {
        Group {
            if let report {
                let tracks = (report.tracks ?? []).filter { $0.category == selection }
                if tracks.isEmpty { Text("No releases").foregroundStyle(.secondary) }
                ForEach(Array(tracks.enumerated()), id: \.offset) { _, track in
                    Section {
                        let releases = track.servingReleases ?? []
                        if releases.isEmpty { Text("No releases").foregroundStyle(.secondary) }
                        ForEach(Array(releases.enumerated()), id: \.offset) { _, release in
                            VStack(alignment: .leading, spacing: 4) {
                                if let name = release.displayName { Text(name).font(.headline) }
                                Text((release.versionCodes ?? []).joined(separator: ", "))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        if let name = track.displayName, tracks.count > 1 || selection == .alpha && name.lowercased() != "alpha" {
                            Text(name)
                        }
                    }
                }
            } else if let error {
                Text(error)
                Button("Shared.Retry") { self.error = nil }
            } else {
                ProgressView().task(id: app.id) { await load() }
            }
        }
    }

    private func load() async {
        error = nil
        do {
            let client = ProviderClient(base: "https://playdeveloperreporting.googleapis.com", token: try await authorization.token())
            let result: Report = try await client.get("/v1beta1/apps/\(app.packageName):fetchReleaseFilterOptions")
            try Task.checkCancellation()
            report = result
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Could not complete the Google Play request.")
        }
    }
}
