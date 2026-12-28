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
    private struct Request: Equatable {
        let accountID: UUID?
        let repository: String
        let base: String
    }

    @Environment(GitHubAccount.self) private var account
    @AppStorage("githubRepository") private var connectedRepository = ""
    private var repository: String { sourceRepository ?? connectedRepository }
    let head: String
    let sourceRepository: String?
    let previous: [CiBuildRun]
    @State private var base = ""
    @State private var commits: [Comparison.Entry] = []
    @State private var error: String?
    @State private var request: Request?

    private var current: Request {
        Request(accountID: account.selectedID, repository: repository, base: base)
    }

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
                    Button("Compare Commits") { request = current }
                        .disabled(base.wholeMatch(of: /[a-fA-F0-9]{7,40}/) == nil)
                }
                if request != nil { ProgressView() }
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
        .disabled(request != nil)
        .navigationTitle("Compare Commits")
        .onAppear {
            if base.isEmpty {
                base = previous.first(where: { $0.attributes.completionStatus == .succeeded })?.attributes.sourceCommit?.commitSha ?? ""
            }
        }
        .onChange(of: current) {
            request = nil
            commits = []
            error = nil
        }
        .task(id: request) {
            if let request { await compare(request) }
        }
    }

    private func compare(_ request: Request) async {
        defer { if self.request == request { self.request = nil } }
        guard request == current else { return }
        error = nil
        commits = []
        do {
            let client = account.client(request.repository)
            var page = 1
            var entries: [Comparison.Entry] = []
            while true {
                let result: Comparison = try await client.get("/compare/\(request.base)...\(head)?per_page=100&page=\(page)")
                guard !Task.isCancelled, request == current else { return }
                entries += result.commits
                if entries.count >= result.total_commits { break }
                guard !result.commits.isEmpty else { throw URLError(.badServerResponse) }
                page += 1
            }
            commits = entries
            if entries.isEmpty { error = String(localized: "No new commits") }
        } catch {
            guard !Task.isCancelled, request == current else { return }
            self.error = error.localizedDescription
        }
    }
}
