import SwiftUI

private struct Comparison: Decodable {
    let commits: [Entry]
    let total_commits: Int
    struct Entry: Decodable {
        let sha: String
        let html_url: URL
        let commit: Detail
        struct Detail: Decodable { let message: String }
    }
}

struct CommitComparison: View {
    @AppStorage("githubRepository") private var connectedRepository = ""
    private var repository: String { sourceRepository ?? connectedRepository }
    let head: String
    let sourceRepository: String?
    let previous: [CiBuildRun]
    @State private var base = ""
    @State private var commits: [Comparison.Entry] = []
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        List {
            if repository.isEmpty {
                Text("Connect the matching GitHub repository in Actions to compare commits.")
            } else {
                Section(repository) {
                    Menu("Earlier Build") {
                        ForEach(previous) { run in
                            Button("#\(run.attributes.number ?? 0)  \(run.attributes.sourceCommit?.message ?? "")") {
                                base = run.attributes.sourceCommit?.commitSha ?? ""
                            }
                        }
                    }.disabled(previous.isEmpty)
                    TextField("Base commit SHA", text: $base)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    LabeledContent("Build commit", value: String(head.prefix(7)))
                    Button("Compare Commits") { Task { await compare() } }
                        .disabled(base.wholeMatch(of: /[a-fA-F0-9]{7,40}/) == nil)
                }
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
                ForEach(commits, id: \.sha) { entry in
                    Link(destination: entry.html_url) {
                        VStack(alignment: .leading) {
                            Text(entry.commit.message)
                            Text(entry.sha.prefix(7)).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .disabled(loading)
        .navigationTitle("Compare Commits")
        .onAppear {
            if base.isEmpty {
                base = previous.first(where: { $0.attributes.completionStatus == .succeeded })?.attributes.sourceCommit?.commitSha ?? ""
            }
        }
        .onChange(of: base) { commits = []; error = nil }
        .onChange(of: repository) { commits = []; error = nil }
    }

    private func compare() async {
        loading = true
        defer { loading = false }
        error = nil
        commits = []
        do {
            let repo = repository
            let client = ProviderClient.github(repo, token: try KeychainService.load(for: .githubToken) ?? "")
            var page = 1
            var entries: [Comparison.Entry] = []
            while true {
                let result: Comparison = try await client.get("/compare/\(base)...\(head)?per_page=100&page=\(page)")
                guard repository == repo else { return }
                entries += result.commits
                if entries.count >= result.total_commits { break }
                guard !result.commits.isEmpty else { throw URLError(.badServerResponse) }
                page += 1
            }
            commits = entries
            if entries.isEmpty { error = String(localized: "No new commits") }
        } catch { self.error = error.localizedDescription }
    }
}
