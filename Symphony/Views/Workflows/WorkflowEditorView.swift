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

    private var loadedAttributes: CiWorkflow.Attributes? {
        if case .edit(let detail) = mode { return detail.workflow.attributes }
        return nil
    }

    private var scheduleTimeZone: String {
        loadedAttributes?.scheduledStartCondition?.schedule?.timezone ?? "UTC"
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
                    name: "\(CiAction.ActionType.build.displayName) \(CiAction.Platform.ios.displayName)",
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
                                    Text("Workflow.Editor.Delete")
                                }
                                Spacer()
                            }
                        }
                        .disabled(isSaving || isDeleting)
                    }
                }
            }
            .navigationTitle(isCreateMode ? LocalizedStringKey("Workflows.New") : "Workflow.Editor.EditTitle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                    .disabled(isSaving || isDeleting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(role: .confirm) {
                            Task { await save() }
                        }
                        .disabled(!canSave || isDeleting)
                    }
                }
            }
            .alert("Workflow.Editor.DeleteConfirmation.Title", isPresented: $showDeleteConfirmation) {
                Button("Shared.Cancel", role: .cancel) {}
                Button("Shared.Delete", role: .destructive) {
                    Task { await deleteWorkflow() }
                }
            } message: {
                Text("Workflow.Editor.DeleteConfirmation.Message \(name)")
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
                    name: "\(CiAction.ActionType.archive.displayName) \(CiAction.Platform.ios.displayName)",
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
        Section("Workflow.Detail.General") {
            TextField("Workflow.Editor.Name", text: $name)
            TextField("Workflow.Detail.Description", text: $workflowDescription, axis: .vertical)
                .lineLimit(2...4)
            TextField("Workflow.Editor.ProjectPlaceholder", text: $containerFilePath)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            if isCreateMode {
                if repositories.isEmpty && isLoadingMetadata {
                    HStack {
                        Text("Workflow.Detail.Repository")
                        Spacer()
                        ProgressView()
                    }
                } else {
                    Picker("Workflow.Detail.Repository", selection: $selectedRepositoryID) {
                        Text("Workflow.Editor.SelectRepository").tag(String?.none)
                        ForEach(repositories) { repo in
                            Text(repo.displayName).tag(Optional(repo.id))
                        }
                    }
                }
            } else if case .edit(let detail) = mode, let repo = detail.repository {
                LabeledContent("Workflow.Detail.Repository", value: repo.displayName)
            }
        }
    }

    private var settingsSection: some View {
        Section("Workflow.Editor.Settings") {
            Toggle("Workflow.Detail.Enabled", isOn: $isEnabled)
            Toggle("Workflow.Detail.CleanBuild", isOn: $clean)
        }
    }

    private var environmentSection: some View {
        Section("Workflow.Detail.Environment") {
            if isLoadingMetadata && xcodeVersions.isEmpty {
                HStack {
                    Text("Workflow.Editor.XcodeVersion")
                    Spacer()
                    ProgressView()
                }
            } else {
                Picker("Workflow.Editor.XcodeVersion", selection: $selectedXcodeVersionID) {
                    Text("Workflow.Editor.SelectXcode").tag(String?.none)
                    ForEach(xcodeVersions) { version in
                        Text(version.displayName).tag(Optional(version.id))
                    }
                }
            }

            if isLoadingMacOsVersions {
                HStack {
                    Text("Workflow.Editor.MacOSVersion")
                    Spacer()
                    ProgressView()
                }
            } else {
                Picker("Workflow.Editor.MacOSVersion", selection: $selectedMacOsVersionID) {
                    Text("Workflow.Editor.SelectMacOS").tag(String?.none)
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
            Toggle("Workflow.StartCondition.Branch", isOn: $branchEnabled)
            if branchEnabled {
                Toggle("Workflow.Editor.AllBranches", isOn: $branchAllMatch)
                if !branchAllMatch {
                    TextField("Workflow.Editor.BranchesPlaceholder", text: $branchPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Workflow.Editor.AutoCancel", isOn: $branchAutoCancel)
            }

            // Tag Start Condition
            Toggle("Workflow.StartCondition.Tag", isOn: $tagEnabled)
            if tagEnabled {
                Toggle("Workflow.Editor.AllTags", isOn: $tagAllMatch)
                if !tagAllMatch {
                    TextField("Workflow.Editor.TagsPlaceholder", text: $tagPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Workflow.Editor.AutoCancel", isOn: $tagAutoCancel)
            }

            // Pull Request Start Condition
            Toggle("Workflow.StartCondition.PullRequest", isOn: $prEnabled)
            if prEnabled {
                Toggle("Workflow.Editor.AnySourceBranch", isOn: $prSourceAllMatch)
                if !prSourceAllMatch {
                    TextField("Workflow.Editor.SourceBranches", text: $prSourcePatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Workflow.Editor.AnyTargetBranch", isOn: $prDestAllMatch)
                if !prDestAllMatch {
                    TextField("Workflow.Editor.TargetBranches", text: $prDestPatternsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }
                Toggle("Workflow.Editor.AutoCancel", isOn: $prAutoCancel)
            }

            // Scheduled Start Condition
            Toggle("Workflow.StartCondition.Schedule", isOn: $scheduleEnabled)
            if scheduleEnabled {
                Picker("Workflow.Editor.Frequency", selection: $scheduleFrequency) {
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
                    Stepper("Workflow.Editor.Time \(scheduleTimeZone) \(String(format: "%02d:%02d", scheduleHour, scheduleMinute))",
                            value: $scheduleHour, in: 0...23)
                }
                TextField("Workflow.Editor.ScheduleBranchPlaceholder", text: $scheduleBranchText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        } header: {
            Text("Workflow.StartConditions")
        } footer: {
            Text("Workflow.Editor.PatternsFooter")
        }
    }

    private var actionsSection: some View {
        Section("Workflow.Actions") {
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
                .tint(.primary)
            }
            .onDelete { offsets in
                actions.remove(atOffsets: offsets)
            }

            Button {
                isAddingAction = true
            } label: {
                Label("Workflow.Editor.AddAction", systemImage: "plus.circle")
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
            filesAndFoldersRule: loadedAttributes?.branchStartCondition?.filesAndFoldersRule ?? .anyFile,
            autoCancel: branchAutoCancel
        )
    }

    private func buildTagCondition() -> CiTagStartCondition? {
        guard tagEnabled else { return nil }
        return CiTagStartCondition(
            source: Self.parseMatcher(allMatch: tagAllMatch, text: tagPatternsText),
            filesAndFoldersRule: loadedAttributes?.tagStartCondition?.filesAndFoldersRule ?? .anyFile,
            autoCancel: tagAutoCancel
        )
    }

    private func buildPullRequestCondition() -> CiPullRequestStartCondition? {
        guard prEnabled else { return nil }
        return CiPullRequestStartCondition(
            source: Self.parseMatcher(allMatch: prSourceAllMatch, text: prSourcePatternsText),
            destination: Self.parseMatcher(allMatch: prDestAllMatch, text: prDestPatternsText),
            filesAndFoldersRule: loadedAttributes?.pullRequestStartCondition?.filesAndFoldersRule ?? .anyFile,
            autoCancel: prAutoCancel
        )
    }

    private func buildScheduledCondition() -> CiScheduledStartCondition? {
        guard scheduleEnabled else { return nil }
        let orderedDays = CiScheduledStartCondition.Schedule.Day.allCases.filter { scheduleDays.contains($0) }
        let loadedSource = loadedAttributes?.scheduledStartCondition?.source
        let source = loadedSource != nil && scheduleBranchText == Self.formatPatterns(loadedSource)
            ? loadedSource
            : Self.parseMatcher(allMatch: false, text: scheduleBranchText.isEmpty ? "main" : scheduleBranchText)
        return CiScheduledStartCondition(
            source: source,
            schedule: .init(
                frequency: scheduleFrequency,
                days: scheduleFrequency == .weekly ? orderedDays : nil,
                hour: scheduleFrequency == .hourly ? nil : scheduleHour,
                minute: scheduleMinute,
                timezone: scheduleTimeZone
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
    var original: CiAction?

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
        self.original = action
    }

    var displayTitle: String {
        if !name.isEmpty { return name }
        return "\(actionType.displayName) \(platform.displayName)"
    }

    var subtitle: String {
        var parts = [actionType.displayName, platform.displayName]
        if !scheme.isEmpty {
            parts.append(String(localized: "Workflow.Action.Scheme \(scheme)"))
        }
        if isRequiredToPass {
            parts.append(String(localized: "Workflow.Action.Required"))
        }
        return parts.joined(separator: " · ")
    }

    func toCiAction() -> CiAction {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedScheme = scheme.trimmingCharacters(in: .whitespacesAndNewlines)
        var result = CiAction(
            name: trimmedName.isEmpty ? "\(actionType.displayName) \(platform.displayName)" : trimmedName,
            actionType: actionType,
            destination: actionType == .archive ? nil : destination,
            buildDistributionAudience: actionType == .archive ? buildDistributionAudience : nil,
            scheme: trimmedScheme.isEmpty ? nil : trimmedScheme,
            platform: platform,
            isRequiredToPass: isRequiredToPass
        )
        guard let original else { return result }

        // Settings the editor doesn't show, or shows a default for, keep their loaded values.
        let loaded = EditableAction(action: original)
        guard actionType == loaded.actionType, platform == loaded.platform else { return result }
        result.testConfiguration = original.testConfiguration
        if destination == loaded.destination {
            result.destination = original.destination
        }
        if buildDistributionAudience == loaded.buildDistributionAudience {
            result.buildDistributionAudience = original.buildDistributionAudience
        }
        return result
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
                Section("Build.Actions.Action") {
                    TextField("Workflow.Editor.ActionName", text: $action.name)
                    Picker("Workflow.Editor.ActionType", selection: $action.actionType) {
                        ForEach(CiAction.ActionType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    }
                    Picker("Workflow.Editor.Platform", selection: $action.platform) {
                        ForEach(CiAction.Platform.allCases, id: \.self) { platform in
                            Text(platform.displayName).tag(platform)
                        }
                    }
                    TextField("Workflow.Editor.Scheme", text: $action.scheme)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("Workflow.Editor.Configuration") {
                    if action.actionType == .archive {
                        Picker("Workflow.Editor.Distribution", selection: $action.buildDistributionAudience) {
                            ForEach(CiAction.BuildDistributionAudience.allCases, id: \.self) { audience in
                                Text(audience.displayName).tag(audience)
                            }
                        }
                    } else {
                        Picker("Workflow.Editor.Destination", selection: $action.destination) {
                            ForEach(action.platform.validDestinations, id: \.self) { dest in
                                Text(dest.displayName).tag(dest)
                            }
                        }
                    }
                    Toggle("Workflow.Editor.RequiredToPass", isOn: $action.isRequiredToPass)
                }
            }
            .navigationTitle(isNew ? LocalizedStringKey("Workflow.Editor.AddAction") : "Workflow.Editor.EditAction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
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
