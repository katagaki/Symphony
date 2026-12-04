import SwiftUI

struct WorkflowEditorView: View {
    enum Mode {
        case create(productID: String, defaultContainerPath: String?)
        case edit(detail: CiWorkflowDetail)
    }

    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let api: AppStoreConnectAPI
    var onSaved: (CiWorkflow) -> Void
    var onDeleted: ((String) -> Void)?

    // MARK: - Form State

    @State private var name: String = ""
    @State private var workflowDescription: String = ""
    @State private var containerFilePath: String = ""
    @State private var isEnabled: Bool = true
    @State private var clean: Bool = false

    // Environment & Repository
    @State private var xcodeVersions: [CiXcodeVersion] = []
    @State private var macOsVersions: [CiMacOsVersion] = []
    @State private var repositories: [ScmRepository] = []
    @State private var selectedXcodeVersionID: String?
    @State private var selectedMacOsVersionID: String?
    @State private var selectedRepositoryID: String?
    @State private var isLoadingMetadata = false
    @State private var isLoadingMacOsVersions = false

    // Start Conditions
    @State private var branchEnabled = false
    @State private var branchAllMatch = false
    @State private var branchPatternsText = "main"
    @State private var branchAutoCancel = true

    @State private var tagEnabled = false
    @State private var tagAllMatch = true
    @State private var tagPatternsText = ""
    @State private var tagAutoCancel = true

    @State private var prEnabled = false
    @State private var prSourceAllMatch = true
    @State private var prSourcePatternsText = ""
    @State private var prDestAllMatch = false
    @State private var prDestPatternsText = "main"
    @State private var prAutoCancel = true

    @State private var scheduleEnabled = false
    @State private var scheduleFrequency: CiScheduledStartCondition.Schedule.Frequency = .daily
    @State private var scheduleDays: Set<CiScheduledStartCondition.Schedule.Day> = [.monday]
    @State private var scheduleHour: Int = 9
    @State private var scheduleMinute: Int = 0
    @State private var scheduleBranchText: String = "main"

    // Actions
    @State private var actions: [EditableAction] = []
    @State private var editingAction: EditableAction?
    @State private var isAddingAction = false

    // Save / Delete State
    @State private var isSaving = false
    @State private var isDeleting = false
    @State private var showDeleteConfirmation = false
    @State private var error: String?

    private var isCreateMode: Bool {
        if case .create = mode { return true }
        return false
    }

    private var canSave: Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedContainer = containerFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedContainer.isEmpty, !actions.isEmpty else {
            return false
        }
        if isCreateMode {
            return selectedRepositoryID != nil
                && selectedXcodeVersionID != nil
                && selectedMacOsVersionID != nil
        }
        return true
    }

    init(
        mode: Mode,
        api: AppStoreConnectAPI,
        onSaved: @escaping (CiWorkflow) -> Void,
        onDeleted: ((String) -> Void)? = nil
    ) {
        self.mode = mode
        self.api = api
        self.onSaved = onSaved
        self.onDeleted = onDeleted

        switch mode {
        case .create(_, let defaultContainerPath):
            _containerFilePath = State(initialValue: defaultContainerPath ?? "")
            _branchEnabled = State(initialValue: true)
            _branchAllMatch = State(initialValue: false)
            _branchPatternsText = State(initialValue: "main")
            _actions = State(initialValue: [
                EditableAction(
                    name: "Build iOS",
                    actionType: .build,
                    platform: .ios,
                    scheme: "",
                    destination: .anyIosSimulator,
                    buildDistributionAudience: .appStoreEligible,
                    isRequiredToPass: true
                )
            ])
        case .edit(let detail):
            let attrs = detail.workflow.attributes
            _name = State(initialValue: attrs.name)
            _workflowDescription = State(initialValue: attrs.description ?? "")
            _containerFilePath = State(initialValue: attrs.containerFilePath ?? "")
            _isEnabled = State(initialValue: attrs.isEnabled ?? true)
            _clean = State(initialValue: attrs.clean ?? false)
            _selectedXcodeVersionID = State(initialValue: detail.workflow.relationships?.xcodeVersion?.data?.id ?? detail.xcodeVersion?.id)
            _selectedMacOsVersionID = State(initialValue: detail.workflow.relationships?.macOsVersion?.data?.id ?? detail.macOsVersion?.id)
            _selectedRepositoryID = State(initialValue: detail.workflow.relationships?.repository?.data?.id ?? detail.repository?.id)

            if let branch = attrs.branchStartCondition {
                _branchEnabled = State(initialValue: true)
                _branchAllMatch = State(initialValue: branch.source?.isAllMatch ?? false)
                _branchPatternsText = State(initialValue: Self.formatPatterns(branch.source))
                _branchAutoCancel = State(initialValue: branch.autoCancel ?? true)
            }
            if let tag = attrs.tagStartCondition {
                _tagEnabled = State(initialValue: true)
                _tagAllMatch = State(initialValue: tag.source?.isAllMatch ?? false)
                _tagPatternsText = State(initialValue: Self.formatPatterns(tag.source))
                _tagAutoCancel = State(initialValue: tag.autoCancel ?? true)
            }
            if let pr = attrs.pullRequestStartCondition {
                _prEnabled = State(initialValue: true)
                _prSourceAllMatch = State(initialValue: pr.source?.isAllMatch ?? true)
                _prSourcePatternsText = State(initialValue: Self.formatPatterns(pr.source))
                _prDestAllMatch = State(initialValue: pr.destination?.isAllMatch ?? false)
                _prDestPatternsText = State(initialValue: Self.formatPatterns(pr.destination))
                _prAutoCancel = State(initialValue: pr.autoCancel ?? true)
            }
            if let scheduled = attrs.scheduledStartCondition {
                _scheduleEnabled = State(initialValue: true)
                _scheduleFrequency = State(initialValue: scheduled.schedule?.frequency ?? .daily)
                _scheduleDays = State(initialValue: Set(scheduled.schedule?.days ?? [.monday]))
                _scheduleHour = State(initialValue: scheduled.schedule?.hour ?? 9)
                _scheduleMinute = State(initialValue: scheduled.schedule?.minute ?? 0)
                _scheduleBranchText = State(initialValue: Self.formatPatterns(scheduled.source))
            }
            _actions = State(initialValue: (attrs.actions ?? []).map(EditableAction.init(action:)))
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                generalSection
                settingsSection
                environmentSection
                startConditionsSection
                actionsSection

                if case .edit = mode {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            HStack {
                                Spacer()
                                if isDeleting {
                                    ProgressView()
                                } else {
                                    Text("Delete Workflow")
                                }
                                Spacer()
                            }
                        }
                        .disabled(isSaving || isDeleting)
                    }
                }
            }
            .navigationTitle(isCreateMode ? "New Workflow" : "Edit Workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isSaving || isDeleting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(isCreateMode ? "Create" : "Save")
                        }
                    }
                    .disabled(!canSave || isSaving || isDeleting)
                }
            }
            .alert("Delete Workflow?", isPresented: $showDeleteConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    Task { await deleteWorkflow() }
                }
            } message: {
                Text("This permanently deletes \"\(name)\" from Xcode Cloud. Existing build history may no longer be accessible.")
            }
            .sheet(item: $editingAction) { action in
                WorkflowActionEditorSheet(action: action) { updated in
                    if let idx = actions.firstIndex(where: { $0.id == updated.id }) {
                        actions[idx] = updated
                    }
                }
            }
            .sheet(isPresented: $isAddingAction) {
                let draft = EditableAction(
                    name: "Archive iOS",
                    actionType: .archive,
                    platform: .ios,
                    scheme: actions.first?.scheme ?? "",
                    destination: .anyIosSimulator,
                    buildDistributionAudience: .appStoreEligible,
                    isRequiredToPass: true
                )
                WorkflowActionEditorSheet(action: draft, isNew: true) { created in
                    actions.append(created)
                }
            }
            .task {
                await loadMetadata()
            }
            .onChange(of: selectedXcodeVersionID) { _, newID in
                guard let newID else { return }
                Task { await loadMacOsVersions(forXcodeVersionID: newID) }
            }
        }
    }

    // MARK: - Sections

    private var generalSection: some View {
        Section("General") {
            TextField("Workflow Name", text: $name)
            TextField("Description", text: $workflowDescription, axis: .vertical)
                .lineLimit(2...4)
            TextField("Project / Workspace (e.g. App.xcodeproj)", text: $containerFilePath)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if isCreateMode {
                if repositories.isEmpty && isLoadingMetadata {
                    HStack {
                        Text("Repository")
                        Spacer()
                        ProgressView()
                    }
                } else {
                    Picker("Repository", selection: $selectedRepositoryID) {
                        Text("Select Repository").tag(String?.none)
                        ForEach(repositories) { repo in
                            Text(repo.displayName).tag(Optional(repo.id))
                        }
                    }
                }
            } else if case .edit(let detail) = mode, let repo = detail.repository {
                LabeledContent("Repository", value: repo.displayName)
            }
        }
    }

    private var settingsSection: some View {
        Section("Settings") {
            Toggle("Enabled", isOn: $isEnabled)
            Toggle("Clean Build", isOn: $clean)
        }
    }

    private var environmentSection: some View {
        Section("Environment") {
            if isLoadingMetadata && xcodeVersions.isEmpty {
                HStack {
                    Text("Xcode Version")
                    Spacer()
                    ProgressView()
                }
            } else {
                Picker("Xcode Version", selection: $selectedXcodeVersionID) {
                    Text("Select Xcode").tag(String?.none)
                    ForEach(xcodeVersions) { version in
                        Text(version.displayName).tag(Optional(version.id))
                    }
                }
            }

            if isLoadingMacOsVersions {
                HStack {
                    Text("macOS Version")
                    Spacer()
                    ProgressView()
                }
            } else {
                Picker("macOS Version", selection: $selectedMacOsVersionID) {
                    Text("Select macOS").tag(String?.none)
                    ForEach(macOsVersions) { version in
                        Text(version.displayName).tag(Optional(version.id))
                    }
                }
                .disabled(macOsVersions.isEmpty)
            }
        }
    }

    private var startConditionsSection: some View {
        Section {
            // Branch Start Condition
            Toggle("Branch Changes", isOn: $branchEnabled)
            if branchEnabled {
                Toggle("All Branches", isOn: $branchAllMatch)
                if !branchAllMatch {
                    TextField("Branches (comma-separated, * for prefix)", text: $branchPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Auto-Cancel Superseded Builds", isOn: $branchAutoCancel)
            }

            // Tag Start Condition
            Toggle("Tag Changes", isOn: $tagEnabled)
            if tagEnabled {
                Toggle("All Tags", isOn: $tagAllMatch)
                if !tagAllMatch {
                    TextField("Tags (comma-separated, * for prefix)", text: $tagPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Auto-Cancel Superseded Builds", isOn: $tagAutoCancel)
            }

            // Pull Request Start Condition
            Toggle("Pull Request Changes", isOn: $prEnabled)
            if prEnabled {
                Toggle("Any Source Branch", isOn: $prSourceAllMatch)
                if !prSourceAllMatch {
                    TextField("Source Branches", text: $prSourcePatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Any Target Branch", isOn: $prDestAllMatch)
                if !prDestAllMatch {
                    TextField("Target Branches", text: $prDestPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Auto-Cancel Superseded Builds", isOn: $prAutoCancel)
            }

            // Scheduled Start Condition
            Toggle("Schedule", isOn: $scheduleEnabled)
            if scheduleEnabled {
                Picker("Frequency", selection: $scheduleFrequency) {
                    ForEach(CiScheduledStartCondition.Schedule.Frequency.allCases, id: \.self) { freq in
                        Text(freq.displayName).tag(freq)
                    }
                }
                if scheduleFrequency == .weekly {
                    HStack(spacing: 6) {
                        ForEach(CiScheduledStartCondition.Schedule.Day.allCases, id: \.self) { day in
                            let selected = scheduleDays.contains(day)
                            Button(day.shortName) {
                                if selected && scheduleDays.count > 1 {
                                    scheduleDays.remove(day)
                                } else {
                                    scheduleDays.insert(day)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(selected ? .accentColor : .secondary)
                            .controlSize(.mini)
                        }
                    }
                }
                if scheduleFrequency != .hourly {
                    Stepper("Hour (UTC): \(String(format: "%02d", scheduleHour)):\(String(format: "%02d", scheduleMinute))",
                            value: $scheduleHour, in: 0...23)
                }
                TextField("Branch (e.g. main)", text: $scheduleBranchText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        } header: {
            Text("Start Conditions")
        } footer: {
            Text("Use commas for multiple patterns and a trailing * for prefix matching (e.g. release/*).")
        }
    }

    private var actionsSection: some View {
        Section("Actions") {
            ForEach(actions) { action in
                Button {
                    editingAction = action
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.displayTitle)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(action.subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .onDelete { offsets in
                actions.remove(atOffsets: offsets)
            }

            Button {
                isAddingAction = true
            } label: {
                Label("Add Action", systemImage: "plus.circle")
            }
        }
    }

    // MARK: - Networking

    private func loadMetadata() async {
        isLoadingMetadata = true
        do {
            async let fetchedXcode = api.listXcodeVersions()
            let fetchedRepos: [ScmRepository]
            if case .create(let productID, _) = mode {
                fetchedRepos = try await api.listPrimaryRepositories(forProductID: productID)
            } else {
                fetchedRepos = []
            }
            xcodeVersions = try await fetchedXcode
            repositories = fetchedRepos

            if selectedRepositoryID == nil {
                selectedRepositoryID = repositories.first?.id
            }
            if selectedXcodeVersionID == nil {
                selectedXcodeVersionID = xcodeVersions.first?.id
            }
            if let xcodeID = selectedXcodeVersionID {
                await loadMacOsVersions(forXcodeVersionID: xcodeID)
            }
        } catch {
            self.error = error.localizedDescription
        }
        isLoadingMetadata = false
    }

    private func loadMacOsVersions(forXcodeVersionID xcodeID: String) async {
        isLoadingMacOsVersions = true
        do {
            let versions = try await api.listMacOsVersions(forXcodeVersionID: xcodeID)
            macOsVersions = versions
            if let current = selectedMacOsVersionID, !versions.contains(where: { $0.id == current }) {
                selectedMacOsVersionID = versions.first?.id
            } else if selectedMacOsVersionID == nil {
                selectedMacOsVersionID = versions.first?.id
            }
        } catch {
            self.error = error.localizedDescription
        }
        isLoadingMacOsVersions = false
    }

    private func save() async {
        isSaving = true
        error = nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDescription = workflowDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedContainer = containerFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiActions = actions.map { $0.toCiAction() }

        let branchCondition = buildBranchCondition()
        let tagCondition = buildTagCondition()
        let prCondition = buildPullRequestCondition()
        let scheduleCondition = buildScheduledCondition()

        do {
            let saved: CiWorkflow
            switch mode {
            case .create(let productID, _):
                guard let repoID = selectedRepositoryID,
                      let xcodeID = selectedXcodeVersionID,
                      let macOsID = selectedMacOsVersionID else {
                    isSaving = false
                    return
                }
                let request = CiWorkflowCreateRequest(
                    attributes: .init(
                        name: trimmedName,
                        description: trimmedDescription,
                        isEnabled: isEnabled,
                        isLockedForEditing: false,
                        clean: clean,
                        containerFilePath: trimmedContainer,
                        actions: apiActions,
                        branchStartCondition: branchCondition,
                        tagStartCondition: tagCondition,
                        pullRequestStartCondition: prCondition,
                        scheduledStartCondition: scheduleCondition
                    ),
                    relationships: .init(
                        xcodeVersion: .init(data: .init(type: "ciXcodeVersions", id: xcodeID)),
                        macOsVersion: .init(data: .init(type: "ciMacOsVersions", id: macOsID)),
                        product: .init(data: .init(type: "ciProducts", id: productID)),
                        repository: .init(data: .init(type: "scmRepositories", id: repoID))
                    )
                )
                saved = try await api.createWorkflow(request: request)

            case .edit(let detail):
                let relationships: CiWorkflowUpdateRequest.Relationships? = {
                    let xcodeRel = selectedXcodeVersionID.map {
                        CiWorkflowUpdateRequest.Relationships.Relationship(
                            data: APIResourceIdentifier(type: "ciXcodeVersions", id: $0)
                        )
                    }
                    let macOsRel = selectedMacOsVersionID.map {
                        CiWorkflowUpdateRequest.Relationships.Relationship(
                            data: APIResourceIdentifier(type: "ciMacOsVersions", id: $0)
                        )
                    }
                    guard xcodeRel != nil || macOsRel != nil else { return nil }
                    return .init(xcodeVersion: xcodeRel, macOsVersion: macOsRel)
                }()

                let request = CiWorkflowUpdateRequest(
                    id: detail.workflow.id,
                    attributes: .init(
                        name: trimmedName,
                        description: trimmedDescription,
                        isEnabled: isEnabled,
                        clean: clean,
                        containerFilePath: trimmedContainer,
                        actions: apiActions,
                        branchStartCondition: branchCondition.map(PatchValue.value) ?? .null,
                        tagStartCondition: tagCondition.map(PatchValue.value) ?? .null,
                        pullRequestStartCondition: prCondition.map(PatchValue.value) ?? .null,
                        scheduledStartCondition: scheduleCondition.map(PatchValue.value) ?? .null
                    ),
                    relationships: relationships
                )
                saved = try await api.updateWorkflow(id: detail.workflow.id, request: request)
            }
            onSaved(saved)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
        isSaving = false
    }

    private func deleteWorkflow() async {
        guard case .edit(let detail) = mode else { return }
        isDeleting = true
        error = nil
        do {
            try await api.deleteWorkflow(id: detail.workflow.id)
            onDeleted?(detail.workflow.id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
        isDeleting = false
    }

    // MARK: - Condition Builders

    private func buildBranchCondition() -> CiBranchStartCondition? {
        guard branchEnabled else { return nil }
        return CiBranchStartCondition(
            source: Self.parseMatcher(allMatch: branchAllMatch, text: branchPatternsText),
            filesAndFoldersRule: CiFilesAndFoldersRule(mode: "START_IF_ANY_FILE_MATCHES", matchers: []),
            autoCancel: branchAutoCancel
        )
    }

    private func buildTagCondition() -> CiTagStartCondition? {
        guard tagEnabled else { return nil }
        return CiTagStartCondition(
            source: Self.parseMatcher(allMatch: tagAllMatch, text: tagPatternsText),
            filesAndFoldersRule: CiFilesAndFoldersRule(mode: "START_IF_ANY_FILE_MATCHES", matchers: []),
            autoCancel: tagAutoCancel
        )
    }

    private func buildPullRequestCondition() -> CiPullRequestStartCondition? {
        guard prEnabled else { return nil }
        return CiPullRequestStartCondition(
            source: Self.parseMatcher(allMatch: prSourceAllMatch, text: prSourcePatternsText),
            destination: Self.parseMatcher(allMatch: prDestAllMatch, text: prDestPatternsText),
            filesAndFoldersRule: CiFilesAndFoldersRule(mode: "START_IF_ANY_FILE_MATCHES", matchers: []),
            autoCancel: prAutoCancel
        )
    }

    private func buildScheduledCondition() -> CiScheduledStartCondition? {
        guard scheduleEnabled else { return nil }
        let orderedDays = CiScheduledStartCondition.Schedule.Day.allCases.filter { scheduleDays.contains($0) }
        return CiScheduledStartCondition(
            source: Self.parseMatcher(allMatch: false, text: scheduleBranchText.isEmpty ? "main" : scheduleBranchText),
            schedule: .init(
                frequency: scheduleFrequency,
                days: scheduleFrequency == .weekly ? orderedDays : nil,
                hour: scheduleFrequency == .hourly ? nil : scheduleHour,
                minute: scheduleMinute,
                timezone: "UTC"
            )
        )
    }

    private static func parseMatcher(allMatch: Bool, text: String) -> CiGitPatternMatcher {
        if allMatch {
            return CiGitPatternMatcher(isAllMatch: true, patterns: nil)
        }
        let parts = text
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let patterns: [CiGitPatternMatcher.Pattern] = parts.map { raw in
            if raw.hasSuffix("*") {
                return .init(pattern: String(raw.dropLast()), isPrefix: true)
            }
            return .init(pattern: raw, isPrefix: false)
        }
        if patterns.isEmpty {
            return CiGitPatternMatcher(isAllMatch: true, patterns: nil)
        }
        return CiGitPatternMatcher(isAllMatch: false, patterns: patterns)
    }

    private static func formatPatterns(_ matcher: CiGitPatternMatcher?) -> String {
        guard let patterns = matcher?.patterns else { return "" }
        return patterns.compactMap { item -> String? in
            guard let text = item.pattern, !text.isEmpty else { return nil }
            return item.isPrefix == true ? "\(text)*" : text
        }.joined(separator: ", ")
    }
}

// MARK: - Editable Action Model & Sheet

struct EditableAction: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var actionType: CiAction.ActionType
    var platform: CiAction.Platform
    var scheme: String
    var destination: CiAction.Destination
    var buildDistributionAudience: CiAction.BuildDistributionAudience
    var isRequiredToPass: Bool

    init(
        name: String,
        actionType: CiAction.ActionType,
        platform: CiAction.Platform,
        scheme: String,
        destination: CiAction.Destination,
        buildDistributionAudience: CiAction.BuildDistributionAudience,
        isRequiredToPass: Bool
    ) {
        self.name = name
        self.actionType = actionType
        self.platform = platform
        self.scheme = scheme
        self.destination = destination
        self.buildDistributionAudience = buildDistributionAudience
        self.isRequiredToPass = isRequiredToPass
    }

    init(action: CiAction) {
        let platform = action.platform ?? .ios
        self.name = action.name ?? ""
        self.actionType = action.actionType ?? .build
        self.platform = platform
        self.scheme = action.scheme ?? ""
        self.destination = action.destination ?? platform.defaultDestination
        self.buildDistributionAudience = action.buildDistributionAudience ?? .appStoreEligible
        self.isRequiredToPass = action.isRequiredToPass ?? true
    }

    var displayTitle: String {
        if !name.isEmpty { return name }
        return "\(actionType.displayName) \(platform.displayName)"
    }

    var subtitle: String {
        var parts = [actionType.displayName, platform.displayName]
        if !scheme.isEmpty {
            parts.append("Scheme: \(scheme)")
        }
        if isRequiredToPass {
            parts.append("Required")
        }
        return parts.joined(separator: " · ")
    }

    func toCiAction() -> CiAction {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScheme = scheme.trimmingCharacters(in: .whitespacesAndNewlines)
        return CiAction(
            name: trimmedName.isEmpty ? "\(actionType.displayName) \(platform.displayName)" : trimmedName,
            actionType: actionType,
            destination: actionType == .archive ? nil : destination,
            buildDistributionAudience: actionType == .archive ? buildDistributionAudience : nil,
            scheme: trimmedScheme.isEmpty ? nil : trimmedScheme,
            platform: platform,
            isRequiredToPass: isRequiredToPass
        )
    }
}

private struct WorkflowActionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var action: EditableAction
    let isNew: Bool
    let onSave: (EditableAction) -> Void

    init(action: EditableAction, isNew: Bool = false, onSave: @escaping (EditableAction) -> Void) {
        _action = State(initialValue: action)
        self.isNew = isNew
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Action") {
                    TextField("Name (optional)", text: $action.name)
                    Picker("Type", selection: $action.actionType) {
                        ForEach(CiAction.ActionType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    Picker("Platform", selection: $action.platform) {
                        ForEach(CiAction.Platform.allCases, id: \.self) { platform in
                            Text(platform.displayName).tag(platform)
                        }
                    }
                    TextField("Scheme", text: $action.scheme)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("Configuration") {
                    if action.actionType == .archive {
                        Picker("Distribution", selection: $action.buildDistributionAudience) {
                            ForEach(CiAction.BuildDistributionAudience.allCases, id: \.self) { audience in
                                Text(audience.displayName).tag(audience)
                            }
                        }
                    } else {
                        Picker("Destination", selection: $action.destination) {
                            ForEach(action.platform.validDestinations, id: \.self) { dest in
                                Text(dest.displayName).tag(dest)
                            }
                        }
                    }
                    Toggle("Required to Pass", isOn: $action.isRequiredToPass)
                }
            }
            .navigationTitle(isNew ? "Add Action" : "Edit Action")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Add" : "Done") {
                        onSave(action)
                        dismiss()
                    }
                }
            }
            .onChange(of: action.platform) { _, newPlatform in
                if !newPlatform.validDestinations.contains(action.destination) {
                    action.destination = newPlatform.defaultDestination
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
