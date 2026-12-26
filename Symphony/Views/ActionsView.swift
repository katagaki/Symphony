import SwiftUI

private struct Workflows: Decodable {
    let workflows: [Workflow]
    struct Workflow: Decodable, Identifiable {
        let id: Int
        let name: String
        let state: String
    }
}

private struct Runs: Decodable {
    let workflow_runs: [Run]
    struct Run: Decodable, Identifiable {
        let id: Int
        var workflow_id: Int? = nil
        let run_number: Int
        let display_title: String
        let status: String
        let conclusion: String?
        let html_url: URL?
    }
}

struct ActionsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("githubRepository") private var repository = ""
    @State private var name = ""
    @State private var token = ""
    @State private var workflows: [Workflows.Workflow]?
    @State private var recent: [Int: [Runs.Run]] = [:]
    @State private var loading = false
    @State private var error: String?

    private struct Repository: Decodable {
        let full_name: String
    }

    @State private var repositories: [Repository] = []
    @State private var code: GitHubAuthorization.Code?
    @State private var authorizing: Task<Void, Never>?
    @State private var filter = ""
    @State private var restored = false

    var body: some View {
        NavigationStack {
            ZStack {
                if !signedIn, let auth = GitHubAuthorization.configured {
                    if let authorizing {
                        GitHubCodeBanner(code: code) { authorizing.cancel() }
                    } else {
                        SignInBanner(
                            image: "GitHubActionsMark",
                            title: "GitHub Actions",
                            message: "GitHub will request full access to public and private repositories for workflows and commit comparisons.",
                            error: error
                        ) {
                            Button {
                                signIn(auth)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(decorative: "GitHubActionsMark").resizable().frame(width: 20, height: 20)
                                    Text("Sign in with GitHub").font(.callout.weight(.medium))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .foregroundStyle(colorScheme == .dark ? Color.black : .white)
                                .background(colorScheme == .dark ? Color.white : .black, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    content
                }
            }
            .disabled(loading)
            .navigationTitle("Actions")
            .task {
                guard !restored else { return }
                restored = true
                do {
                    guard let saved = try KeychainService.load(for: .githubToken) else { return }
                    token = saved
                    signedIn = true
                    name = repository
                    await listRepositories()
                } catch { self.error = ProviderClient.message(for: error, fallback: "Sign-in failed") }
            }
        }
    }

    private var content: some View {
        List {
            if let workflows {
                Text(repository).font(.headline)
                WorkflowSections(workflows: workflows, client: .github(repository, token: token), recent: $recent)
                if workflows.isEmpty { Text("No workflows found") }
                Button("Change Repository") {
                    self.workflows = nil
                    Task { await listRepositories() }
                }
            } else if !token.isEmpty && signedIn {
                Section("Repositories") {
                    TextField("Filter repositories", text: $filter).autocorrectionDisabled()
                    ForEach(repositories.filter { filter.isEmpty || $0.full_name.localizedCaseInsensitiveContains(filter) },
                            id: \.full_name) { repo in
                        Button {
                            name = repo.full_name
                            Task { await connect() }
                        } label: {
                            Label(repo.full_name, systemImage: "book.closed")
                                .foregroundStyle(.primary)
                        }
                    }
                    if repositories.isEmpty && !loading { Button("Shared.Retry") { Task { await listRepositories() } } }
                }
            } else {
                Section {
                    TextField("owner/repository", text: $name)
                    SecureField("GitHub access token", text: $token)
                    Button("Connect") { Task { await connect() } }
                        .disabled(name.wholeMatch(of: /[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+/) == nil || token.isEmpty)
                } footer: {
                    Text("GitHub sign-in is not configured in this build. You can use a personal access token.")
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if loading { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            if signedIn {
                Button("Disconnect", role: .destructive) {
                    KeychainService.delete(for: .githubToken)
                    repository = ""
                    name = ""
                    token = ""
                    workflows = nil
                    recent = [:]
                    repositories = []
                    filter = ""
                    signedIn = false
                    error = nil
                }
            }
        }
        .refreshable {
            guard signedIn else { return }
            if workflows != nil { await connect() } else { await listRepositories() }
        }
    }

    @State private var signedIn = false

    private func signIn(_ auth: GitHubAuthorization) {
        guard authorizing == nil else { return }
        error = nil
        authorizing = Task {
            defer { authorizing = nil; code = nil }
            do {
                let challenge = try await auth.begin()
                code = challenge
                let credential = try await auth.authorize(challenge)
                try Task.checkCancellation()
                try KeychainService.save(credential, for: .githubToken)
                token = credential
                signedIn = true
                repository = ""
                code = nil
                await listRepositories()
            } catch {
                self.error = ProviderClient.message(for: error, fallback: "Sign-in failed")
            }
        }
    }

    private func listRepositories() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient(base: "https://api.github.com", token: token)
            var page = 1
            var all: [Repository] = []
            while true {
                let result: [Repository] = try await client.get("/user/repos?sort=full_name&per_page=100&page=\(page)")
                all += result
                if result.count < 100 { break }
                page += 1
            }
            repositories = all
        } catch { self.error = ProviderClient.message(for: error, fallback: "Could not load repositories.") }
    }

    private func connect() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient.github(name, token: token)
            var all: [Workflows.Workflow] = []
            var page = 1
            while true {
                let result: Workflows = try await client.get("/actions/workflows?per_page=100&page=\(page)")
                all += result.workflows
                if result.workflows.count < 100 { break }
                page += 1
            }
            if try KeychainService.load(for: .githubToken) != token {
                try KeychainService.save(token, for: .githubToken)
            }
            signedIn = true
            repository = name
            workflows = all
            recent = [:]
            if !all.isEmpty {
                let result: Runs = try await client.get("/actions/runs?per_page=100")
                recent = Dictionary(grouping: result.workflow_runs, by: { $0.workflow_id ?? -1 })
            }
        } catch { self.error = ProviderClient.message(for: error, fallback: "Could not load workflows.") }
    }
}

private struct GitHubCodeBanner: View {
    let code: GitHubAuthorization.Code?
    let cancel: () -> Void

    var body: some View {
        SignInBanner(
            image: "GitHubActionsMark",
            title: "GitHub Actions",
            message: "Enter this code on GitHub, then return to Conductor."
        ) {
            if let code {
                Text(code.user_code)
                    .font(.largeTitle.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.quaternary, in: .rect(cornerRadius: 16))
                Button {
                    UIPasteboard.general.string = code.user_code
                    UIApplication.shared.open(code.verification_uri)
                } label: {
                    Label("Copy Code and Open GitHub", systemImage: "doc.on.doc")
                        .font(.callout.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.primary)
                .foregroundStyle(Color(uiColor: .systemBackground))
            } else {
                ProgressView()
            }
        }
        .overlay(alignment: .topTrailing) {
            Button(role: .cancel) { cancel() }
                .buttonStyle(.glass)
                .padding()
        }
    }
}

private struct WorkflowRuns: View {
    let workflow: Workflows.Workflow
    let client: ProviderClient?
    @Binding var runs: [Runs.Run]
    @State private var ref = ""
    @State private var inputs = ""
    @State private var error: String?
    @State private var busy = false
    @State private var success = false
    @State private var pending: String?

    var body: some View {
        List {
            if workflow.state == "active" {
                Section {
                    TextField("Branch or tag", text: $ref)
                    TextField("Inputs (optional JSON object)", text: $inputs, axis: .vertical)
                    Button("Run Workflow") { pending = "/actions/workflows/\(workflow.id)/dispatches" }
                        .disabled(ref.isEmpty)
                } footer: {
                    Text("Manual runs require workflow_dispatch.")
                }
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if busy { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            if success { Label("Request accepted", systemImage: "checkmark.circle") }
            Section("Recent Runs") {
                ForEach(runs) { run in
                    VStack(alignment: .leading) {
                        let title = "#\(run.run_number)  \(run.display_title)"
                        if let url = run.html_url {
                            Link(title, destination: url)
                        } else {
                            Text(title)
                        }
                        HStack {
                            Text(run.conclusion ?? run.status).foregroundStyle(.secondary)
                            Spacer()
                            if run.status == "completed" {
                                Button("Re-run") { pending = "/actions/runs/\(run.id)/rerun" }
                            } else {
                                Button("Cancel Run", role: .destructive) { pending = "/actions/runs/\(run.id)/cancel" }
                            }
                        }.font(.subheadline)
                    }.buttonStyle(.borderless)
                }
            }
        }
        .navigationTitle(workflow.name)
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
            let result: Runs = try await client.get("/actions/workflows/\(workflow.id)/runs")
            runs = result.workflow_runs
        } catch { self.error = ProviderClient.message(for: error, fallback: "Could not complete the workflow request.") }
    }

    private func simulate(_ path: String) {
        if path.hasSuffix("/dispatches") {
            let id = (runs.first?.run_number ?? 0) + 1
            runs.insert(.init(id: id, run_number: id, display_title: workflow.name + " · " + ref,
                              status: "queued", conclusion: nil, html_url: nil), at: 0)
        } else if let index = runs.firstIndex(where: { path.hasPrefix("/actions/runs/\($0.id)/") }) {
            let run = runs[index]
            let cancel = path.hasSuffix("/cancel")
            runs[index] = .init(id: run.id, run_number: run.run_number, display_title: run.display_title,
                                status: cancel ? "completed" : "queued",
                                conclusion: cancel ? "cancelled" : nil, html_url: nil)
        }
    }
}

private extension Workflows.Workflow {
    var sampleRuns: [Runs.Run] {
        let number = id * 20 + 63
        let titles: (String, String) = switch id {
        case 1: ("Add home screen widgets", "Update dependencies")
        case 2: ("Release 2.4.0", "Release 2.3.1")
        default: ("Update setup guide", "Refresh API examples")
        }
        return [
            .init(id: number, run_number: number, display_title: name + " · main",
                  status: "in_progress", conclusion: nil, html_url: nil),
            .init(id: number - 1, run_number: number - 1, display_title: titles.0,
                  status: "completed", conclusion: "success", html_url: nil),
            .init(id: number - 2, run_number: number - 2, display_title: titles.1,
                  status: "completed", conclusion: "failure", html_url: nil)
        ]
    }
}

struct DemoRepositories: View {
    @State private var filter = ""
    @State private var history: [String: [Int: [Runs.Run]]] = [:]
    private let workflows: [Workflows.Workflow] = [
        .init(id: 1, name: "Build and Test", state: "active"),
        .init(id: 2, name: "Publish to Google Play", state: "active"),
        .init(id: 3, name: "Deploy Documentation", state: "active")
    ]
    private let repositories = DemoData.apps.map {
        "yorigami/" + $0.attributes.name.lowercased().replacingOccurrences(of: " ", with: "-")
    }.sorted()

    var body: some View {
        NavigationStack {
            List {
                Section("Repositories") {
                    ForEach(repositories.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }, id: \.self) { repo in
                        NavigationLink {
                            List {
                                WorkflowSections(
                                    workflows: workflows,
                                    client: nil,
                                    recent: Binding(get: { history[repo] ?? [:] }, set: { history[repo] = $0 })
                                )
                            }
                            .navigationTitle(repo)
                            .navigationSubtitle("Demo Mode")
                        } label: {
                            Label(repo, systemImage: "book.closed")
                        }
                    }
                }
            }
            .searchable(text: $filter, prompt: "Filter repositories")
            .navigationTitle("Actions")
            .navigationSubtitle("Demo Mode")
        }
    }
}

private struct WorkflowSections: View {
    let workflows: [Workflows.Workflow]
    let client: ProviderClient?
    @Binding var recent: [Int: [Runs.Run]]

    private func binding(for workflow: Workflows.Workflow) -> Binding<[Runs.Run]> {
        Binding {
            recent[workflow.id] ?? (client == nil ? workflow.sampleRuns : [])
        } set: {
            recent[workflow.id] = $0
        }
    }

    var body: some View {
        ForEach(workflows) { workflow in
            Section {
                NavigationLink {
                    if let client {
                        WorkflowRuns(workflow: workflow, client: client, runs: binding(for: workflow))
                    } else {
                        WorkflowRuns(workflow: workflow, client: nil, runs: binding(for: workflow))
                            .navigationSubtitle("Demo Mode")
                    }
                } label: {
                    Label(workflow.name, systemImage: "gearshape.2").font(.headline)
                }
                let runs = binding(for: workflow).wrappedValue
                ForEach(runs.prefix(3)) { run in
                    HStack {
                        Image(systemName: run.symbol)
                            .foregroundStyle(run.color)
                            .accessibilityLabel(run.conclusion ?? run.status)
                        Text("#\(run.run_number)").foregroundStyle(.secondary)
                        Text(run.display_title).lineLimit(2)
                    }
                    .font(.subheadline)
                }
            }
        }
    }
}

private extension Runs.Run {
    var symbol: String {
        switch conclusion ?? status {
        case "success": "checkmark.circle.fill"
        case "failure": "xmark.circle.fill"
        case "in_progress": "arrow.triangle.2.circlepath.circle.fill"
        default: "clock.fill"
        }
    }

    var color: Color {
        switch conclusion ?? status {
        case "success": .green
        case "failure": .red
        case "in_progress": .blue
        default: .secondary
        }
    }
}
