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
        let html_url: URL
    }
}

struct ActionsView: View {
    @AppStorage("githubRepository") private var repository = ""
    @State private var name = ""
    @State private var token = ""
    @State private var workflows: [Workflows.Workflow]?
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let workflows {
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
                    Button("Change Repository") { self.workflows = nil }
                } else {
                    Section {
                        TextField("owner/repository", text: $name)
                        SecureField("GitHub access token", text: $token)
                        Button("Connect") { Task { await connect() } }
                            .disabled(name.wholeMatch(of: /[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+/) == nil || token.isEmpty)
                    } footer: {
                        Text("Grant Actions access to manage runs and Contents read access to compare builds. The token is saved in Keychain.")
                    }
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if !repository.isEmpty {
                    Button("Disconnect", role: .destructive) {
                        KeychainService.delete(for: .githubToken)
                        repository = ""
                        name = ""
                        token = ""
                        workflows = nil
                        error = nil
                    }
                }
                if loading { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .disabled(loading)
            .navigationTitle("Actions")
            .task {
                guard workflows == nil, name.isEmpty, !repository.isEmpty else { return }
                name = repository
                token = (try? KeychainService.load(for: .githubToken)) ?? ""
                if !token.isEmpty { await connect() }
            }
            .refreshable { if workflows != nil { await connect() } }
        }
    }

    private func connect() async {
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
            repository = name
            workflows = all
        } catch { self.error = error.localizedDescription }
    }
}

private struct WorkflowRuns: View {
    let workflow: Workflows.Workflow
    let client: ProviderClient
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
                        Link("#\(run.run_number)  \(run.display_title)", destination: run.html_url)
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
                _ = try await client.request(path, method: "POST", body: body)
                success = true
            }
            let result: Runs = try await client.get("/actions/workflows/\(workflow.id)/runs")
            runs = result.workflow_runs
        } catch { self.error = error.localizedDescription }
    }
}
