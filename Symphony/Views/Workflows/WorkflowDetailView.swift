import SwiftUI

struct WorkflowDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let workflow: CiWorkflow
    let api: AppStoreConnectAPI?
    let isDemoMode: Bool
    var onWorkflowUpdated: ((CiWorkflow) -> Void)?
    var onWorkflowDeleted: ((String) -> Void)?

    @State private var detail: CiWorkflowDetail?
    @State private var isLoadingDetail = false
    @State private var isTogglingEnabled = false
    @State private var showEditor = false
    @State private var error: String?
    @State private var loadError: String?

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    init(
        workflow: CiWorkflow,
        api: AppStoreConnectAPI,
        onWorkflowUpdated: ((CiWorkflow) -> Void)? = nil,
        onWorkflowDeleted: ((String) -> Void)? = nil
    ) {
        self.workflow = workflow
        self.api = api
        self.isDemoMode = false
        self.onWorkflowUpdated = onWorkflowUpdated
        self.onWorkflowDeleted = onWorkflowDeleted
    }

    init(workflow: CiWorkflow, demoMode: Bool) {
        self.workflow = workflow
        self.api = nil
        self.isDemoMode = true
    }

    private var currentWorkflow: CiWorkflow {
        detail?.workflow ?? workflow
    }

    private var canEdit: Bool {
        !isDemoMode && api != nil && currentWorkflow.attributes.isLockedForEditing != true
    }

    var body: some View {
        let wf = currentWorkflow
        NavigationStack {
            List {
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                if let loadError {
                    Section {
                        Label(loadError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Button("Shared.Retry") {
                            Task { await loadWorkflowDetail() }
                        }
                        .disabled(isLoadingDetail)
                    }
                }

                Section("Workflow.Detail.General") {
                    LabeledContent("Workflow.Detail.Name", value: wf.attributes.name)
                    if let description = wf.attributes.description, !description.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Workflow.Detail.Description")
                                .foregroundStyle(.secondary)
                            Text(description)
                        }
                    }
                    if let container = wf.attributes.containerFilePath, !container.isEmpty {
                        LabeledContent("Workflow.Detail.Project", value: container)
                    }
                    if let repo = detail?.repository {
                        LabeledContent("Workflow.Detail.Repository", value: repo.displayName)
                    }
                }

                Section("Workflow.Detail.Status") {
                    Group {
                        if canEdit {
                            Toggle(isOn: Binding(
                                get: { wf.attributes.isEnabled == true },
                                set: { newValue in
                                    Task { await setEnabled(newValue) }
                                }
                            )) {
                                HStack(spacing: 8) {
                                    Text("Workflow.Detail.Enabled")
                                    if isTogglingEnabled {
                                        ProgressView()
                                            .controlSize(.small)
                                    }
                                }
                            }
                            .disabled(isTogglingEnabled)
                        } else {
                            LabeledContent("Workflow.Detail.Enabled") {
                                if wf.attributes.isEnabled == true {
                                    Label("Workflow.Detail.Yes", systemImage: "checkmark.circle.fill")
                                        .foregroundStyle(.green)
                                        .labelStyle(.iconOnly)
                                } else {
                                    Label("Workflow.Detail.No", systemImage: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                        .labelStyle(.iconOnly)
                                }
                            }
                        }

                        if let clean = wf.attributes.clean {
                            LabeledContent("Workflow.Detail.CleanBuild") {
                                Text(clean ? LocalizedStringKey("Workflow.Detail.Yes") : "Workflow.Detail.No")
                            }
                        }

                        if wf.attributes.isLockedForEditing == true {
                            LabeledContent("Workflow.Detail.Locked") {
                                Label("Workflow.Detail.Yes", systemImage: "lock.fill")
                                    .foregroundStyle(.orange)
                                    .labelStyle(.iconOnly)
                            }
                        }
                    }
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                }

                if detail?.xcodeVersion != nil || detail?.macOsVersion != nil || isLoadingDetail {
                    Section("Workflow.Detail.Environment") {
                        if let xcode = detail?.xcodeVersion {
                            LabeledContent {
                                Text(xcode.displayName)
                            } label: {
                                Text(verbatim: "Xcode")
                            }
                        }
                        if let macOs = detail?.macOsVersion {
                            LabeledContent {
                                Text(macOs.displayName)
                            } label: {
                                Text(verbatim: "macOS")
                            }
                        }
                        if isLoadingDetail && detail?.xcodeVersion == nil && detail?.macOsVersion == nil {
                            HStack {
                                Text("Workflow.Detail.LoadingEnvironment")
                                    .foregroundStyle(.secondary)
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                }

                if hasStartConditions(wf) {
                    Section("Workflow.StartConditions") {
                        if let branch = wf.attributes.branchStartCondition {
                            LabeledContent("Workflow.StartCondition.Branch", value: branch.source?.summaryText ?? CiGitPatternMatcher.allText)
                        }
                        if let tag = wf.attributes.tagStartCondition {
                            LabeledContent("Workflow.StartCondition.Tag", value: tag.source?.summaryText ?? CiGitPatternMatcher.allText)
                        }
                        if let pr = wf.attributes.pullRequestStartCondition {
                            let src = pr.source?.summaryText ?? CiGitPatternMatcher.anyText
                            let dst = pr.destination?.summaryText ?? CiGitPatternMatcher.anyText
                            LabeledContent("Workflow.StartCondition.PullRequest", value: "\(src) → \(dst)")
                        }
                        if let scheduled = wf.attributes.scheduledStartCondition {
                            LabeledContent("Workflow.StartCondition.Schedule", value: formatSchedule(scheduled))
                        }
                    }
                }

                if let actions = wf.attributes.actions, !actions.isEmpty {
                    Section("Workflow.Actions") {
                        ForEach(actions) { action in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.name ?? action.actionType?.displayName ?? String(localized: "Build.Actions.Action"))
                                    .font(.headline)
                                Text(actionSummary(action))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                if let lastModified = wf.attributes.lastModifiedDate {
                    Section("Workflow.Detail.Activity") {
                        LabeledContent("Workflow.Detail.LastModified") {
                            Text(Self.formatDate(lastModified))
                        }
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .navigationTitle("Workflow.Detail.Title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canEdit {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showEditor = true
                        } label: {
                            Label("Workflow.Detail.Edit", systemImage: "pencil")
                        }
                        .disabled(detail == nil)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sheet(isPresented: $showEditor) {
            if let api, let detail {
                WorkflowEditorView(
                    mode: .edit(detail: detail),
                    api: api,
                    onSaved: { updated in
                        self.detail?.workflow = updated
                        onWorkflowUpdated?(updated)
                        Task { await loadWorkflowDetail() }
                    },
                    onDeleted: { deletedID in
                        onWorkflowDeleted?(deletedID)
                        dismiss()
                    }
                )
            }
        }
        .task {
            await loadWorkflowDetail()
        }
    }

    // MARK: - Actions

    private func loadWorkflowDetail() async {
        guard !isDemoMode, let api else { return }
        isLoadingDetail = true
        do {
            let fetched = try await api.getWorkflowDetail(id: workflow.id)
            detail = fetched
            error = nil
            loadError = nil
        } catch {
            if !Task.isCancelled {
                loadError = error.localizedDescription
            }
        }
        isLoadingDetail = false
    }

    private func setEnabled(_ enabled: Bool) async {
        guard let api else { return }
        isTogglingEnabled = true
        error = nil
        let previous = currentWorkflow.attributes.isEnabled
        if var existing = detail {
            existing.workflow.attributes.isEnabled = enabled
            detail = existing
        }
        do {
            let updated = try await api.setWorkflowEnabled(id: workflow.id, isEnabled: enabled)
            if var existing = detail {
                existing.workflow.attributes.isEnabled = updated.attributes.isEnabled
                existing.workflow.attributes.lastModifiedDate = updated.attributes.lastModifiedDate
                detail = existing
            }
            onWorkflowUpdated?(updated)
        } catch {
            if var existing = detail {
                existing.workflow.attributes.isEnabled = previous
                detail = existing
            }
            self.error = error.localizedDescription
        }
        isTogglingEnabled = false
    }

    // MARK: - Formatting

    private func hasStartConditions(_ wf: CiWorkflow) -> Bool {
        wf.attributes.branchStartCondition != nil
            || wf.attributes.tagStartCondition != nil
            || wf.attributes.pullRequestStartCondition != nil
            || wf.attributes.scheduledStartCondition != nil
    }

    private func formatSchedule(_ scheduled: CiScheduledStartCondition) -> String {
        guard let schedule = scheduled.schedule else { return String(localized: "Workflow.StartCondition.Scheduled") }
        var parts: [String] = []
        if let freq = schedule.frequency {
            parts.append(freq.displayName)
        }
        if let days = schedule.days, !days.isEmpty {
            parts.append(days.map(\.shortName).joined(separator: ", "))
        }
        if let hour = schedule.hour {
            let minute = schedule.minute ?? 0
            parts.append(String(format: "%02d:%02d %@", hour, minute, schedule.timezone ?? "UTC"))
        }
        return parts.joined(separator: " · ")
    }

    private func actionSummary(_ action: CiAction) -> String {
        var parts: [String] = []
        if let type = action.actionType {
            parts.append(type.displayName)
        }
        if let platform = action.platform {
            parts.append(platform.displayName)
        }
        if let scheme = action.scheme, !scheme.isEmpty {
            parts.append(String(localized: "Workflow.Action.Scheme \(scheme)"))
        }
        if action.isRequiredToPass == true {
            parts.append(String(localized: "Workflow.Action.Required"))
        }
        return parts.joined(separator: " · ")
    }

    private static func formatDate(_ dateString: String) -> String {
        guard let date = isoFormatterWithFractional.date(from: dateString)
                ?? isoFormatter.date(from: dateString) else {
            return dateString
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
