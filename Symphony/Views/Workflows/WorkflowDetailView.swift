import SwiftUI

struct WorkflowDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let workflow: CiWorkflow
    let api: AppStoreConnectAPI?
    let isDemoMode: Bool
    @State private var detailedWorkflow: CiWorkflow?
    @State private var isLoading = false
    @State private var error: String?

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

    init(workflow: CiWorkflow, api: AppStoreConnectAPI) {
        self.workflow = workflow
        self.api = api
        self.isDemoMode = false
    }

    init(workflow: CiWorkflow, demoMode: Bool) {
        self.workflow = workflow
        self.api = nil
        self.isDemoMode = true
    }

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView("Workflow.Detail.Loading")
                } else if let error {
                    ContentUnavailableView {
                        Label("Workflows.FailedToLoad", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Shared.Retry") {
                            Task { await loadWorkflow() }
                        }
                    }
                } else {
                    let wf = detailedWorkflow ?? workflow
                    List {
                        Section("Workflow.Detail.General") {
                            LabeledContent("Workflow.Detail.Name", value: wf.attributes.name)
                            if let description = wf.attributes.description, !description.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Workflow.Detail.Description")
                                        .foregroundStyle(.secondary)
                                    Text(description)
                                }
                            }
                        }

                        Section("Workflow.Detail.Status") {
                            Group {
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

                        if let lastModified = wf.attributes.lastModifiedDate {
                            Section("Workflow.Detail.Activity") {
                                LabeledContent("Workflow.Detail.LastModified") {
                                    Text(Self.formatDate(lastModified))
                                }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                }
            }
            .navigationTitle("Workflow.Detail.Title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .task {
            await loadWorkflow()
        }
    }

    private func loadWorkflow() async {
        error = nil
        if isDemoMode {
            detailedWorkflow = workflow
        } else if let api {
            // Render the already-loaded workflow immediately and refresh in the background.
            if let fetched = try? await api.getWorkflow(id: workflow.id) {
                detailedWorkflow = fetched
            }
        }
        isLoading = false
    }

    private static func formatDate(_ dateString: String) -> String {
        guard let date = isoFormatterWithFractional.date(from: dateString)
                ?? isoFormatter.date(from: dateString) else {
            return dateString
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
