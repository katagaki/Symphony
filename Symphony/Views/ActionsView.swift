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
    let demo: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var login: String?

    private struct Profile: Decodable { let login: String }
    @State private var path = NavigationPath()
    @State private var history: [String: [Int: [Runs.Run]]] = [:]
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("githubRepository") private var repository = ""
    @State private var name = ""
    @State private var token = ""
    @State private var loading = false
    @State private var error: String?

    private struct Repository: Decodable {
        let full_name: String
    }

    @State private var repositories: [String] = []
    @State private var code: GitHubAuthorization.Code?
    @State private var authorizing: Task<Void, Never>?
    @State private var filter = ""
    @State private var restored = false

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                if demo || signedIn {
                    repositoryList
                } else if !restored {
                    ProgressView()
                } else if let auth = GitHubAuthorization.configured {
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
                    manualAccess
                }
            }
            .navigationDestination(for: String.self) { repo in
                RepositoryWorkflows(
                    name: repo,
                    client: demo ? nil : .github(repo),
                    recent: Binding(get: { history[repo] ?? [:] }, set: { history[repo] = $0 })
                )
            }
            .task {
                guard !restored else { return }
                restored = true
                if demo {
                    await listRepositories()
                    return
                }
                do {
                    guard try GitHubSession.shared.restore() != nil else { return }
                    signedIn = true
                    name = repository
                    await listRepositories()
                } catch { self.error = ProviderClient.message(for: error, fallback: "Sign-in failed") }
            }
        }
    }

    private var repositoryList: some View {
        let visible = repositories.filter { filter.isEmpty || $0.localizedCaseInsensitiveContains(filter) }
        return List {
            if let error { Text(error).foregroundStyle(.red) }
            if visible.isEmpty && filter.isEmpty && !loading {
                Button("Shared.Retry") { Task { await listRepositories() } }
            }
            ForEach(sections(of: visible), id: \.owner) { section in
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
                    if section.owner == login {
                        Text("Personal")
                    } else {
                        Text(verbatim: section.owner)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if loading && repositories.isEmpty {
                ProgressView()
            } else if visible.isEmpty && !filter.isEmpty {
                ContentUnavailableView.search(text: filter)
            }
        }
        .navigationTitle("Repositories")
        .searchable(text: $filter, placement: .navigationBarDrawer(displayMode: .always), prompt: "Filter repositories")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .refreshable { await listRepositories() }
        .toolbar {
            ToolbarItem(placement: sizeClass == .compact ? .topBarLeading : .topBarTrailing) {
                ServiceAccountMenu(signOut: disconnect) {
                    Label(login.map { "@" + $0 } ?? "GitHub", systemImage: "checkmark")
                }
                .disabled(loading)
            }
        }
    }

    private func sections(of repositories: [String]) -> [(owner: String, repositories: [String])] {
        Dictionary(grouping: repositories) { String($0.prefix { $0 != "/" }) }
            .map { (owner: $0.key, repositories: $0.value) }
            .sorted {
                if ($0.owner == login) != ($1.owner == login) { return $0.owner == login }
                return $0.owner.localizedStandardCompare($1.owner) == .orderedAscending
            }
    }

    private func disconnect() {
        login = nil
        GitHubSession.shared.clear()
        repository = ""
        name = ""
        token = ""
        repositories = []
        history = [:]
        filter = ""
        signedIn = false
        error = nil
    }

    private var manualAccess: some View {
        Form {
            Section {
                TextField("owner/repository", text: $name)
                SecureField("GitHub access token", text: $token)
                Button("Connect") { Task { await connect() } }
                    .disabled(name.wholeMatch(of: /[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+/) == nil || token.isEmpty)
            } footer: {
                Text("GitHub sign-in is not configured in this build. You can use a personal access token.")
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            if loading { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .disabled(loading)
        .navigationTitle("Actions")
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
                let credential = try await auth.authorize(challenge) { UIApplication.shared.applicationState == .active }
                try Task.checkCancellation()
                try GitHubSession.shared.save(credential)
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
        if demo {
            login = "yorigami"
            repositories = DemoData.apps.enumerated().map { index, app in
                (index.isMultiple(of: 2) ? "yorigami/" : "yorigami-labs/")
                    + app.attributes.name.lowercased().replacingOccurrences(of: " ", with: "-")
            }.sorted()
            return
        }
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient.github()
            await loadProfile()
            var page = 1
            var all: [Repository] = []
            while true {
                let result: [Repository] = try await client.get("/user/repos?sort=full_name&per_page=100&page=\(page)")
                all += result
                if result.count < 100 { break }
                page += 1
            }
            repositories = Array(Set(all.map(\.full_name))).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        } catch {
            if ProviderClient.isUnauthorized(error) {
                path = NavigationPath()
                disconnect()
            }
            self.error = ProviderClient.message(for: error, fallback: "Could not load repositories.")
        }
    }

    private func loadProfile() async {
        guard login == nil else { return }
        let profile: Profile? = try? await ProviderClient.github().get("/user")
        login = profile?.login
    }

    private func connect() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        error = nil
        do {
            let client = ProviderClient.github(name, token: token)
            let _: Workflows = try await client.get("/actions/workflows?per_page=1")
            try GitHubSession.shared.save(.init(accessToken: token))
            signedIn = true
            repository = name
            await loadProfile()
            repositories = [name]
            path.append(name)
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
            message: "Enter this code on GitHub, then return to Forge.",
            showsToolbar: true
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
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(role: .cancel) { cancel() }
            }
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
                        if let url = run.html_url {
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

private struct RepositoryWorkflows: View {
    let name: String
    let client: ProviderClient?
    @Binding var recent: [Int: [Runs.Run]]
    @AppStorage("githubRepository") private var repository = ""
    @State private var workflows: [Workflows.Workflow]?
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
            workflows = [
                .init(id: 1, name: "Build and Test", state: "active"),
                .init(id: 2, name: "Publish to Google Play", state: "active"),
                .init(id: 3, name: "Deploy Documentation", state: "active")
            ]
            return
        }
        error = nil
        do {
            var all: [Workflows.Workflow] = []
            var page = 1
            while true {
                let result: Workflows = try await client.get("/actions/workflows?per_page=100&page=\(page)")
                all += result.workflows
                if result.workflows.count < 100 { break }
                page += 1
            }
            try Task.checkCancellation()
            repository = name
            workflows = all
            if !all.isEmpty {
                let result: Runs = try await client.get("/actions/runs?per_page=100")
                recent = Dictionary(grouping: result.workflow_runs, by: { $0.workflow_id ?? -1 })
            }
        } catch {
            self.error = ProviderClient.message(for: error, fallback: "Could not load workflows.")
        }
    }
}

private struct WorkflowSections: View {
    let workflows: [Workflows.Workflow]
    let client: ProviderClient?
    @Binding var recent: [Int: [Runs.Run]]

    @State private var collapsed: Set<Int> = []

    private func binding(for workflow: Workflows.Workflow) -> Binding<[Runs.Run]> {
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
            if expand { collapsed.remove(id) }
            else { collapsed.insert(id) }
        }
    }
}

private struct RunSummary: View {
    let run: Runs.Run

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: run.symbol)
                .font(.title3)
                .foregroundStyle(run.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(run.display_title).font(.subheadline.weight(.medium)).lineLimit(2)
                HStack(spacing: 6) {
                    Text(verbatim: "#\(run.run_number)")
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

private extension Runs.Run {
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
