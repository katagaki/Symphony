import Foundation

nonisolated struct CiBuildRun: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let attributes: Attributes
    let relationships: Relationships?

    nonisolated struct Attributes: Codable, Sendable, Hashable {
        let number: Int?
        let createdDate: String?
        let startedDate: String?
        let finishedDate: String?
        let sourceCommit: SourceCommit?
        let executionProgress: ExecutionProgress?
        let completionStatus: CompletionStatus?
    }

    nonisolated struct SourceCommit: Codable, Sendable, Hashable {
        let commitSha: String?
        let message: String?
        let author: Author?
        var webUrl: String?

        var githubRepository: String? {
            guard let webUrl, let url = URL(string: webUrl), url.host()?.lowercased() == "github.com",
                  url.pathComponents.count >= 5, url.pathComponents[3] == "commit" else { return nil }
            let repo = url.pathComponents[1...2].joined(separator: "/")
            return repo.wholeMatch(of: /[a-zA-Z0-9_-]+\/[a-zA-Z0-9_.-]+/) == nil ? nil : repo
        }

        nonisolated struct Author: Codable, Sendable, Hashable {
            let displayName: String?
        }
    }

    nonisolated struct Relationships: Codable, Sendable, Hashable {
        let sourceBranchOrTag: APIRelationship?
    }
}

nonisolated enum ExecutionProgress: String, Codable, Sendable {
    case pending = "PENDING"
    case running = "RUNNING"
    case complete = "COMPLETE"
}

nonisolated enum CompletionStatus: String, Codable, Sendable {
    case succeeded = "SUCCEEDED"
    case failed = "FAILED"
    case errored = "ERRORED"
    case canceled = "CANCELED"
    case skipped = "SKIPPED"
}
