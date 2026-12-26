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
                if code == nil, authorizing == nil, workflows == nil, !signedIn, let auth = GitHubAuthorization.configured {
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
                    if name.isEmpty { await listRepositories() } else { await connect() }
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private var content: some View {
        List {
            if let code {
                Section {
                    Text(code.user_code).font(.title.monospaced()).textSelection(.enabled)
                    Button("Copy Code and Open GitHub") {
                        UIPasteboard.general.string = code.user_code
                        UIApplication.shared.open(code.verification_uri)
                    }
                    Button(role: .cancel) { authorizing?.cancel() }
                } footer: {
                    Text("Enter this code on GitHub, then return to Conductor.")
                }
            } else if authorizing != nil {
                ProgressView()
            } else if let workflows {
                Section(repository) {
                    ForEach(workflows) { workflow in
                        NavigationLink {
                            WorkflowRuns(workflow: workflow, client: .github(repository, token: token))
                        } label: {
                            Label(workflow.name, systemImage: "gearshape.2")
                        }
                    }
                    if workflows.isEmpty { Text("No workflows found") }
                }
                Button("Change Repository") {
                    self.workflows = nil
                    Task { await listRepositories() }
                }
            } else if !token.isEmpty && signedIn {
                Section("Repositories") {
                    TextField("Filter repositories", text: $filter).autocorrectionDisabled()
                    ForEach(repositories.filter { filter.isEmpty || $0.full_name.localizedCaseInsensitiveContains(filter) },
                            id: \.full_name) { repo in
                        Button(repo.full_name) {
                            name = repo.full_name
                            Task { await connect() }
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
                if !Task.isCancelled { self.error = error.localizedDescription }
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
        } catch { self.error = error.localizedDescription }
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
        } catch { self.error = error.localizedDescription }
    }
}

private struct WorkflowRuns: View {
    let workflow: Workflows.Workflow
    let client: ProviderClient?
    @State private var runs: [Runs.Run] = []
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
            guard let client else {
                if runs.isEmpty { runs = sampleRuns }
                return
            }
            let result: Runs = try await client.get("/actions/workflows/\(workflow.id)/runs")
            runs = result.workflow_runs
        } catch { self.error = error.localizedDescription }
    }

    private var sampleRuns: [Runs.Run] {
        [
            .init(id: 83, run_number: 83, display_title: workflow.name + " · main",
                  status: "in_progress", conclusion: nil, html_url: nil),
            .init(id: 82, run_number: 82, display_title: "Add home screen widgets",
                  status: "completed", conclusion: "success", html_url: nil),
            .init(id: 81, run_number: 81, display_title: "Update dependencies",
                  status: "completed", conclusion: "failure", html_url: nil)
        ]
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

struct DemoWorkflows: View {
    let app: CiApp

    var body: some View {
        List {
            Section(app.demoRepository) {
                ForEach(["Build and Test", "Publish to Google Play", "Deploy Documentation"], id: \.self) { name in
                    NavigationLink {
                        WorkflowRuns(workflow: .init(id: 1, name: name, state: "active"), client: nil)
                            .navigationSubtitle("Demo Mode")
                    } label: {
                        Label(name, systemImage: "gearshape.2")
                    }
                }
            }
        }
        .navigationTitle(app.attributes.name)
        .navigationSubtitle("Demo Mode")
    }
}
