import Foundation

nonisolated struct StoreVersion: Decodable, Identifiable, Sendable {
    let id: String
    let attributes: Attributes

    struct Attributes: Decodable, Sendable {
        let platform: String
        let versionString: String
        let appVersionState: String?
    }
}

nonisolated struct StoreNotes: Decodable, Identifiable, Sendable {
    let id: String
    let attributes: Attributes

    struct Attributes: Decodable, Sendable {
        let locale: String
        let whatsNew: String?
    }
}

nonisolated private struct StoreWrite: Encodable, Sendable {
    let data: Resource

    struct Resource: Encodable, Sendable {
        let type: String
        var id: String?
        let attributes: [String: String]
        var relationships: [String: APIRelationship]?
    }
}

extension AppStoreConnectAPI {
    func versions(appID: String) async throws -> [StoreVersion] {
        try await getAllPages(path: "/v1/apps/\(appID)/appStoreVersions", queryItems: [
            .init(name: "limit", value: "200")
        ])
    }

    func draft(appID: String, platform: String, version: String) async throws -> StoreVersion {
        let request = StoreWrite(data: .init(type: "appStoreVersions", attributes: [
            "platform": platform, "versionString": version, "releaseType": "MANUAL"
        ], relationships: ["app": .init(data: .init(type: "apps", id: appID))]))
        let result: APIResponse<StoreVersion> = try await client.post(path: "/v1/appStoreVersions", body: request)
        return result.data
    }

    func notes(versionID: String) async throws -> [StoreNotes] {
        try await getAllPages(path: "/v1/appStoreVersions/\(versionID)/appStoreVersionLocalizations", queryItems: [])
    }

    func updateNotes(id: String, text: String) async throws -> StoreNotes {
        let request = StoreWrite(data: .init(type: "appStoreVersionLocalizations", id: id,
                                            attributes: ["whatsNew": text]))
        let result: APIResponse<StoreNotes> = try await client.patch(
            path: "/v1/appStoreVersionLocalizations/\(id)", body: request)
        return result.data
    }
}
