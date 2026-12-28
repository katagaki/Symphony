import SwiftUI

struct ActionsView: View {
    @Environment(GitHubAccount.self) private var account
    @State private var filter = ""
    @Binding var path: [String]

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if account.restoring {
                    ProgressView()
                } else if account.signedIn {
                    repositoryList
                } else {
                    GitHubSignInView()
                }
            }
            .navigationDestination(for: String.self) { repo in
                RepositoryView(name: repo)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { AccountsButton() }
            }
        }
        .task(id: account.selectedID) { await account.reload() }
        .onChange(of: account.signedIn) { reset() }
        .onChange(of: account.selectedID) { reset() }
    }

    private func reset() {
        filter = ""
        path = []
    }

    private var repositoryList: some View {
        let sections = account.sections(matching: filter)
        return List {
            if filter.isEmpty { RepositoryListStatus() }
            ForEach(sections, id: \.owner) { section in
                Section {
                    ForEach(section.repositories, id: \.self) { repo in
                        NavigationLink(value: repo) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(repo.split(separator: "/").last.map(String.init) ?? repo).font(.headline)
                                Text(repo).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    if section.owner == account.login {
                        Text("Personal")
                    } else {
                        Text(verbatim: section.owner)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if account.loading && account.repositories.isEmpty {
                ProgressView()
            } else if sections.isEmpty && !filter.isEmpty {
                ContentUnavailableView.search(text: filter)
            }
        }
        .navigationTitle("Repositories")
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .always), prompt: "Filter repositories")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .refreshable { await account.reload() }
    }
}

struct RepositoryListStatus: View {
    @Environment(GitHubAccount.self) private var account

    var body: some View {
        if let error = account.error {
            Text(error).foregroundStyle(.red)
            if account.repositories.isEmpty {
                Button("Shared.Retry") { Task { await account.reload() } }
            }
        } else if account.repositories.isEmpty && !account.loading {
            Text("No repositories found").foregroundStyle(.secondary)
        }
    }
}

struct RepositoryView: View {
    let name: String
    @Environment(GitHubAccount.self) private var account

    var body: some View {
        if let connection = account.selected {
            RepositoryWorkflows(
                name: name,
                client: account.demo ? nil : account.client(name),
                recent: Binding(get: { connection.history[name] ?? [:] }, set: { connection.history[name] = $0 })
            )
            .id(connection.id)
        }
    }
}

private struct WorkflowRuns: View {
    let workflow: GitHubWorkflows.Workflow
    let client: ProviderClient?
    @Binding var runs: [GitHubRun]
    @State private var ref = ""
    @State private var inputs = ""
    @State private var error: String?
    @State private var busy = false
    @State private var success = false
    @State private var pending: String?
    @State private var showDispatch = false

    var body: some View {
        List {
            if workflow.state == "active" {
                Section(isExpanded: $showDispatch) {
                    TextField("Branch or tag", text: $ref)
                    TextField("Inputs (optional JSON object)", text: $inputs, axis: .vertical)
                    Button("Run Workflow") { pending = "/actions/workflows/\(workflow.id)/dispatches" }
                        .disabled(ref.isEmpty)
                    Text("Manual runs require workflow_dispatch.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label("Run Workflow", systemImage: "play.fill")
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if busy { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            if success { Label("Request accepted", systemImage: "checkmark.circle") }
            Section("Recent Runs") {
                ForEach(runs) { run in
                    HStack {
                        if let url = run.htmlURL {
                            Link(destination: url) { RunSummary(run: run) }
                                .buttonStyle(.plain)
                        } else {
                            RunSummary(run: run)
                        }
                        Spacer()
                        if run.status == "completed" {
                            Button("Re-run") { pending = "/actions/runs/\(run.id)/rerun" }
                        } else {
                            Button("Cancel Run", role: .destructive) { pending = "/actions/runs/\(run.id)/cancel" }
                        }
                    }.buttonStyle(.borderless)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(workflow.name)
        .navigationBarTitleDisplayMode(.large)
        .disabled(busy)
        .task { await update() }
        .refreshable { await update() }
        .confirmationDialog("Confirm workflow action", isPresented: Binding(get: { pending != nil },
            set: { if !$0 { pending = nil } }), presenting: pending) { path in
            Button(path.hasSuffix("cancel") ? "Cancel Run" : "Run Workflow") {
                Task { await update(path) }
            }
        }
    }

    private func update(_ path: String? = nil) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        success = false
        do {
            if let path {
                var body: Data?
                if path.hasSuffix("dispatches") {
                    let values = try JSONSerialization.jsonObject(with: Data((inputs.isEmpty ? "{}" : inputs).utf8))
                    guard let object = values as? [String: Any] else { throw CocoaError(.propertyListReadCorrupt) }
                    body = try JSONSerialization.data(withJSONObject: ["ref": ref, "inputs": object])
                }
                guard let client else {
                    simulate(path)
                    success = true
                    return
                }
                _ = try await client.request(path, method: "POST", body: body)
                success = true
            }
            guard let client else { return }
            let result: GitHubRuns = try await client.get("/actions/workflows/\(workflow.id)/runs")
            runs = result.workflowRuns
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Could not complete the workflow request.")
        }
    }

    private func simulate(_ path: String) {
        if path.hasSuffix("/dispatches") {
            let id = (runs.first?.runNumber ?? 0) + 1
            runs.insert(.init(id: id, runNumber: id, displayTitle: workflow.name + " · " + ref,
                              status: "queued", conclusion: nil, htmlURL: nil), at: 0)
        } else if let index = runs.firstIndex(where: { path.hasPrefix("/actions/runs/\($0.id)/") }) {
            let run = runs[index]
            let cancel = path.hasSuffix("/cancel")
            runs[index] = .init(id: run.id, runNumber: run.runNumber, displayTitle: run.displayTitle,
                                status: cancel ? "completed" : "queued",
                                conclusion: cancel ? "cancelled" : nil, htmlURL: nil)
        }
    }
}

private extension GitHubWorkflows.Workflow {
    var sampleRuns: [GitHubRun] {
        let number = id * 20 + 63
        #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
        let titles: (String, String) = switch id {
        case 1: (DemoData.sample("Add a studio clock", "スタジオ時計を追加"),
                 DemoData.sample("Adjust the input meter", "入力メーターを調整"))
        case 2: (DemoData.sample("Release 2.4.0", "バージョン2.4.0を公開"),
                 DemoData.sample("Release 2.3.1", "バージョン2.3.1を公開"))
        default: (DemoData.sample("Revise the studio guide", "スタジオ案内を更新"),
                  DemoData.sample("Add a mixer diagram", "ミキサーの配線図を追加"))
        }
        #else
        let titles: (String, String) = switch id {
        case 1: ("Add home screen widgets", "Update dependencies")
        case 2: ("Release 2.4.0", "Release 2.3.1")
        default: ("Update setup guide", "Refresh API examples")
        }
        #endif
        return [
            .init(id: number, runNumber: number, displayTitle: name + " · main",
                  status: "in_progress", conclusion: nil, htmlURL: nil),
            .init(id: number - 1, runNumber: number - 1, displayTitle: titles.0,
                  status: "completed", conclusion: "success", htmlURL: nil),
            .init(id: number - 2, runNumber: number - 2, displayTitle: titles.1,
                  status: "completed", conclusion: "failure", htmlURL: nil)
        ]
    }
}

private struct RepositoryWorkflows: View {
    @Environment(GitHubAccount.self) private var account
    let name: String
    let client: ProviderClient?
    @Binding var recent: [Int: [GitHubRun]]
    @AppStorage("githubRepository") private var repository = ""
    @State private var workflows: [GitHubWorkflows.Workflow]?
    @State private var error: String?

    var body: some View {
        List {
            if let error {
                Text(error).foregroundStyle(.red)
                Button("Shared.Retry") { Task { await load() } }
            }
            if let workflows {
                if workflows.isEmpty { Text("No workflows found") }
                WorkflowSections(workflows: workflows, client: client, recent: $recent)
            }
        }
        .overlay { if workflows == nil && error == nil { ProgressView() } }
        .listStyle(.sidebar)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.large)
        .task { if workflows == nil { await load() } }
        .refreshable { await load() }
    }

    private func load() async {
        guard let client else {
            #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
            workflows = [
                .init(id: 1, name: DemoData.sample("Build and test", "ビルドとテスト"), state: "active"),
                .init(id: 2, name: DemoData.sample("Publish the app", "アプリを公開"), state: "active"),
                .init(id: 3, name: DemoData.sample("Deploy studio guide", "スタジオ案内を公開"), state: "active")
            ]
            #else
            workflows = [
                .init(id: 1, name: "Build and Test", state: "active"),
                .init(id: 2, name: "Publish to Google Play", state: "active"),
                .init(id: 3, name: "Deploy Documentation", state: "active")
            ]
            #endif
            return
        }
        error = nil
        do {
            var all: [GitHubWorkflows.Workflow] = []
            var page = 1
            while true {
                let result: GitHubWorkflows = try await client.get("/actions/workflows?per_page=100&page=\(page)")
                all += result.workflows
                if result.workflows.count < 100 { break }
                page += 1
            }
            try Task.checkCancellation()
            guard account.selected?.session === client.github else { return }
            repository = name
            workflows = all
            if !all.isEmpty {
                let result: GitHubRuns = try await client.get("/actions/runs?per_page=100")
                recent = Dictionary(grouping: result.workflowRuns, by: { $0.workflowID ?? -1 })
            }
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Could not load workflows.")
        }
    }
}

private struct WorkflowSections: View {
    let workflows: [GitHubWorkflows.Workflow]
    let client: ProviderClient?
    @Binding var recent: [Int: [GitHubRun]]

    @State private var collapsed: Set<Int> = []

    private func binding(for workflow: GitHubWorkflows.Workflow) -> Binding<[GitHubRun]> {
        Binding {
            recent[workflow.id] ?? (client == nil ? workflow.sampleRuns : [])
        } set: {
            recent[workflow.id] = $0
        }
    }

    var body: some View {
        ForEach(workflows) { workflow in
            Section(isExpanded: expanded(workflow.id)) {
                let runs = binding(for: workflow).wrappedValue
                ForEach(runs.prefix(3)) { run in
                    RunSummary(run: run)
                }
                NavigationLink {
                    if let client {
                        WorkflowRuns(workflow: workflow, client: client, runs: binding(for: workflow))
                    } else {
                        WorkflowRuns(workflow: workflow, client: nil, runs: binding(for: workflow))
                            .navigationSubtitle("Demo Mode")
                    }
                } label: {
                    Text("View Workflow").foregroundStyle(.tint)
                }
            } header: {
                Text(workflow.name)
            }
        }
    }

    private func expanded(_ id: Int) -> Binding<Bool> {
        Binding {
            !collapsed.contains(id)
        } set: { expand in
            if expand {
                collapsed.remove(id)
            } else {
                collapsed.insert(id)
            }
        }
    }
}

private struct RunSummary: View {
    let run: GitHubRun

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: run.symbol)
                .font(.title3)
                .foregroundStyle(run.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(run.displayTitle).font(.subheadline.weight(.medium)).lineLimit(2)
                HStack(spacing: 6) {
                    Text(verbatim: "#\(run.runNumber)")
                    Text(run.statusLabel)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private extension GitHubRun {
    var statusLabel: LocalizedStringKey {
        switch conclusion ?? status {
        case "success": "Build.Status.Succeeded"
        case "failure", "timed_out", "startup_failure": "Build.Status.Failed"
        case "in_progress": "Build.Status.Running"
        case "cancelled": "Build.Status.Canceled"
        case "skipped": "Build.Status.Skipped"
        case "queued", "waiting", "requested", "pending": "Build.Status.Pending"
        default: "Build.Status.Unknown"
        }
    }

    var symbol: String {
        switch conclusion ?? status {
        case "success": "checkmark.circle.fill"
        case "failure", "timed_out", "startup_failure": "xmark.circle.fill"
        case "cancelled", "skipped": "minus.circle.fill"
        case "in_progress": "arrow.triangle.2.circlepath.circle.fill"
        default: "clock.fill"
        }
    }

    var color: Color {
        switch conclusion ?? status {
        case "success": .green
        case "failure", "timed_out", "startup_failure": .red
        case "in_progress": .blue
        default: .secondary
        }
    }
}
