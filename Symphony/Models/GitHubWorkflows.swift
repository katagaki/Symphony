import Foundation

struct GitHubWorkflows: Decodable {
    let workflows: [Workflow]
    struct Workflow: Decodable, Identifiable {
        let id: Int
        let name: String
        let state: String
    }
}

struct GitHubRuns: Decodable {
    let workflowRuns: [GitHubRun]

    enum CodingKeys: String, CodingKey {
        case workflowRuns = "workflow_runs"
    }
}

struct GitHubRun: Decodable, Identifiable {
    let id: Int
    var workflowID: Int?
    let runNumber: Int
    let displayTitle: String
    let status: String
    let conclusion: String?
    let htmlURL: URL?

    enum CodingKeys: String, CodingKey {
        case id, status, conclusion
        case workflowID = "workflow_id"
        case runNumber = "run_number"
        case displayTitle = "display_title"
        case htmlURL = "html_url"
    }
}
