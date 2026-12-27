import SwiftUI

struct WorkflowsView: View {
    @Environment(AuthenticationManager.self) private var authManager
    @Namespace private var namespace
    let app: CiApp
    @State private var manager: WorkflowsManager?
    @State private var selectedWorkflow: CiWorkflow?
    @State private var selectedWorkflowForDetail: CiWorkflow?
    @State private var showCreateWorkflow = false
    @State private var forceRefreshIcons = false
    @State private var expandedWorkflows: Set<String> = []

    private let initialBuildCount = 5

    var body: some View {
        Group {
            if let manager {
                if manager.isLoading && manager.workflows.isEmpty {
                    ProgressView("Workflows.Loading")
                } else if let error = manager.error, manager.workflows.isEmpty {
                    ContentUnavailableView {
                        Label("Workflows.FailedToLoad", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Shared.Retry") {
                            Task { await manager.loadWorkflows() }
                        }
                    }
                } else if manager.workflows.isEmpty {
                    ContentUnavailableView {
                        Label("Workflows.NoWorkflows", systemImage: "hammer.fill")
                    } description: {
                        Text("Workflows.NoWorkflowsDescription")
                    } actions: {
                        if !authManager.isDemoMode, manager.productID != nil {
                            Button {
                                showCreateWorkflow = true
                            } label: {
                                Label("Workflows.New", systemImage: "plus")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    List {
                        Section {
                            VStack(spacing: 8) {
                                AppIconView(app: app, forceRefresh: forceRefreshIcons)
                                    .frame(width: 128, height: 128)
                                VStack(spacing: 4) {
                                    Text(app.attributes.name)
                                        .font(.title2)
                                        .bold()
                                    Text(app.attributes.bundleId)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2)
                            .listRowBackground(Color.clear)
                        }
                        .listSectionSpacing(0)
                        ForEach(manager.workflows) { workflow in
                            workflowSection(workflow: workflow, manager: manager)
                        }
                    }
                    .contentMargins(.top, 0, for: .scrollContent)
                    .refreshable {
                        forceRefreshIcons = true
                        await manager.loadWorkflows()
                        forceRefreshIcons = false
                    }
                    .toolbar {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Group {
                                if manager.isRefreshing {
                                    ProgressView()
                                }
                            }
                        }
                        .sharedBackgroundVisibility(.hidden)
                        if !authManager.isDemoMode, manager.productID != nil {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button {
                                    showCreateWorkflow = true
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .accessibilityLabel("Workflows.New")
                            }
                        }
                    }
                }
            } else {
                ProgressView()
            }
        }
        .safeAreaInset(edge: .top) {
            if let manager, manager.isShowingStaleData, !manager.workflows.isEmpty {
                StaleDataBanner(lastUpdated: manager.lastUpdated) {
                    await manager.loadWorkflows()
                }
            }
        }
        .animation(.smooth, value: manager?.isShowingStaleData == true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(value: AppDestination.releases(app)) {
                    Label("Releases", systemImage: "shippingbox")
                        .labelStyle(.titleOnly)
                }
            }
        }
        .alert(
            "Workflows.FailedToUpdate",
            isPresented: Binding(
                get: { manager?.toggleError != nil },
                set: { if !$0 { manager?.toggleError = nil } }
            ),
            presenting: manager?.toggleError
        ) { _ in
        } message: { error in
            Text(error)
        }
        .sheet(item: $selectedWorkflow) { workflow in
            if authManager.isDemoMode {
                StartBuildView(workflow: workflow, demoMode: true)
                    .interactiveDismissDisabled()
                    .navigationTransition(.zoom(sourceID: "startBuild-\(workflow.id)", in: namespace))
            } else if let api = authManager.api {
                StartBuildView(workflow: workflow, api: api)
                    .interactiveDismissDisabled()
                    .navigationTransition(.zoom(sourceID: "startBuild-\(workflow.id)", in: namespace))
            }
        }
        .sheet(item: $selectedWorkflowForDetail) { workflow in
            if authManager.isDemoMode {
                WorkflowDetailView(workflow: workflow, demoMode: true)
                    .navigationTransition(.zoom(sourceID: "viewWorkflow-\(workflow.id)", in: namespace))
            } else if let api = authManager.api {
                WorkflowDetailView(
                    workflow: workflow,
                    api: api,
                    onWorkflowUpdated: { updated in
                        manager?.applyUpdatedWorkflow(updated)
                    },
                    onWorkflowDeleted: { deletedID in
                        manager?.removeWorkflow(id: deletedID)
                    }
                )
                .navigationTransition(.zoom(sourceID: "viewWorkflow-\(workflow.id)", in: namespace))
            }
        }
        .sheet(isPresented: $showCreateWorkflow) {
            if let api = authManager.api, let productID = manager?.productID {
                let defaultContainer = manager?.workflows.compactMap(\.attributes.containerFilePath).first
                WorkflowEditorView(
                    mode: .create(productID: productID, defaultContainerPath: defaultContainer),
                    api: api,
                    onSaved: { created in
                        manager?.addCreatedWorkflow(created)
                    }
                )
            }
        }
        .task {
            if manager == nil {
                let m: WorkflowsManager
                if authManager.isDemoMode {
                    m = WorkflowsManager(demoMode: true, app: app)
                } else {
                    guard let api = authManager.api else { return }
                    m = WorkflowsManager(api: api, app: app)
                }
                manager = m
                await m.loadWorkflows()
            }
            // The view keeps its manager when a build is pushed, so refreshing resumes on return.
            if !Task.isCancelled {
                manager?.startAutoRefresh()
            }
        }
        .onDisappear {
            manager?.stopAutoRefresh()
        }
    }

    @ViewBuilder
    private func workflowSection(workflow: CiWorkflow, manager: WorkflowsManager) -> some View {
        Section {
            let builds = manager.buildRunsByWorkflow[workflow.id] ?? []
            if manager.isLoadingBuilds {
                ProgressView()
                    .frame(maxWidth: .infinity)
            } else if builds.isEmpty {
                Text("Workflows.NoBuildsYet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                let isExpanded = expandedWorkflows.contains(workflow.id)
                let visibleBuilds = isExpanded ? builds : Array(builds.prefix(initialBuildCount))
                ForEach(visibleBuilds) { buildRun in
                    let previous = builds.filter { candidate in
                        (candidate.attributes.number ?? 0) < (buildRun.attributes.number ?? 0)
                            && candidate.attributes.sourceCommit?.commitSha != nil
                            && candidate.relationships?.sourceBranchOrTag?.data?.id == buildRun.relationships?.sourceBranchOrTag?.data?.id
                    }
                    let route = BuildRunRoute(app: app, buildRun: buildRun, previous: previous)
                    NavigationLink(value: AppDestination.build(route)) {
                        HStack(spacing: 16) {
                            BuildStatusIcon(
                                progress: buildRun.attributes.executionProgress,
                                status: buildRun.attributes.completionStatus
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Build #\(buildRun.attributes.number ?? 0)")
                                    .font(.headline)
                                if let branchName = manager.branchNamesByBuildRun[buildRun.id] {
                                    HStack(spacing: 2) {
                                        Image(systemName: "arrow.triangle.branch")
                                        Text(branchName)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                if let commit = buildRun.attributes.sourceCommit,
                                   let message = commit.message {
                                    Text(message)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                if !isExpanded && builds.count > initialBuildCount {
                    Button {
                        withAnimation {
                            _ = expandedWorkflows.insert(workflow.id)
                        }
                    } label: {
                        Text("Workflows.ShowMore \(builds.count - initialBuildCount)")
                            .font(.subheadline)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        } header: {
            HStack(spacing: 6) {
                Text(workflow.attributes.name)
                if workflow.attributes.isEnabled == false {
                    Text("Workflows.Disabled")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                Group {
                    if !authManager.isDemoMode && workflow.attributes.isLockedForEditing != true {
                        Menu {
                            Button {
                                selectedWorkflowForDetail = workflow
                            } label: {
                                Label("Workflows.DetailsAndEdit", systemImage: "slider.horizontal.3")
                            }
                            Button {
                                Task { await manager.toggleWorkflowEnabled(workflow) }
                            } label: {
                                if workflow.attributes.isEnabled == false {
                                    Label("Workflows.Enable", systemImage: "play.circle")
                                } else {
                                    Label("Workflows.Disable", systemImage: "pause.circle")
                                }
                            }
                        } label: {
                            Text(Image(systemName: "ellipsis"))
                        }
                    } else {
                        Button {
                            selectedWorkflowForDetail = workflow
                        } label: {
                            Text(Image(systemName: "info"))
                        }
                        .accessibilityLabel("Workflow.Detail.Title")
                    }
                }
                .controlSize(.regular)
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .tint(.primary)
                .matchedTransitionSource(id: "viewWorkflow-\(workflow.id)", in: namespace)
                Button {
                    selectedWorkflow = workflow
                } label: {
                    Text("Workflows.StartBuild")
                }
                .controlSize(.regular)
                .buttonStyle(.glassProminent)
                .matchedTransitionSource(id: "startBuild-\(workflow.id)", in: namespace)
            }
        }
    }
}
