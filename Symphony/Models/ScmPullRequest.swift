import Foundation

nonisolated struct ScmPullRequest: Decodable, Identifiable, Sendable, Hashable {
    let id: String
    let attributes: Attributes

    nonisolated struct Attributes: Decodable, Sendable, Hashable {
        let title: String?
        let number: Int?
        let sourceBranchName: String?
        let isClosed: Bool?
    }
}
