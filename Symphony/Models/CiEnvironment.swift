import Foundation

nonisolated struct CiXcodeVersion: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let attributes: Attributes

    nonisolated struct Attributes: Codable, Sendable, Hashable {
        let version: String?
        let name: String?
    }

    var displayName: String {
        attributes.name ?? attributes.version ?? id
    }
}

nonisolated struct CiMacOsVersion: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let attributes: Attributes

    nonisolated struct Attributes: Codable, Sendable, Hashable {
        let version: String?
        let name: String?
    }

    var displayName: String {
        attributes.name ?? attributes.version ?? id
    }
}

nonisolated struct ScmRepository: Codable, Identifiable, Sendable, Hashable {
    let id: String
    let attributes: Attributes

    nonisolated struct Attributes: Codable, Sendable, Hashable {
        let ownerName: String?
        let repositoryName: String?
        let httpCloneUrl: String?
    }

    var displayName: String {
        if let owner = attributes.ownerName, let repo = attributes.repositoryName {
            return "\(owner)/\(repo)"
        }
        return attributes.repositoryName ?? id
    }
}
