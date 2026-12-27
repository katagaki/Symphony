import Foundation

nonisolated struct StoreVersion: Decodable, Identifiable, Sendable {
    let id: String
    var attributes: Attributes

    var relationships: Relationships? = nil
    struct Relationships: Decodable, Sendable { let build: APIRelationship? }

    enum Stage {
        case upcoming, current, past
    }

    var platform: AppBuild.Platform? {
        AppBuild.Platform(rawValue: attributes.platform)
    }

    var stage: Stage {
        switch attributes.appVersionState {
        case "READY_FOR_DISTRIBUTION": .current
        case "REPLACED_WITH_NEW_VERSION": .past
        default: .upcoming
        }
    }

    var editable: Bool {
        ["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "INVALID_BINARY", "REJECTED", "METADATA_REJECTED"].contains(attributes.appVersionState ?? "")
    }

    struct Attributes: Decodable, Sendable {
        let platform: String
        let versionString: String
        var appVersionState: String?
        var releaseType: String? = nil
    }
}

nonisolated struct StoreNotes: Decodable, Identifiable, Sendable {
    let id: String
    let attributes: Attributes

    struct Attributes: Decodable, Sendable {
        var locale: String
        var whatsNew: String?
        var promotionalText: String?
        var description: String?
        var keywords: String?
        var supportUrl: String?
        var marketingUrl: String?

        var fields: [String: String] {
            ["whatsNew": whatsNew ?? "", "promotionalText": promotionalText ?? "",
             "description": description ?? "", "keywords": keywords ?? "",
             "supportUrl": supportUrl ?? "", "marketingUrl": marketingUrl ?? ""]
        }

        func changes(from original: Self?) -> [String: String?] {
            let previous = original?.fields ?? [:]
            var result = fields.filter { $0.value != (previous[$0.key] ?? "") }
                .mapValues { $0.isEmpty ? nil : $0 }
            if original == nil { result["locale"] = locale }
            return result
        }
    }
}

nonisolated private struct StoreWrite: Encodable, Sendable {
    let data: Resource

    struct Resource: Encodable, Sendable {
        let type: String
        var id: String?
        var attributes: [String: String]? = nil
        var relationships: [String: APIRelationship]?
    }
}

extension AppStoreConnectAPI {
    func versions(appID: String) async throws -> [StoreVersion] {
        try await getAllPages(path: "/v1/apps/\(appID)/appStoreVersions", queryItems: [
            .init(name: "limit", value: "200"),
            .init(name: "include", value: "build"),
            .init(name: "fields[builds]", value: "version")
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

    func saveLocalization(versionID: String, original: StoreNotes?, attributes: StoreNotes.Attributes) async throws -> StoreNotes {
        let body = LocalizationWrite(data: .init(id: original?.id, attributes: attributes.changes(from: original?.attributes),
            relationships: original == nil ? ["appStoreVersion": .init(data: .init(type: "appStoreVersions", id: versionID))] : nil))
        let result: APIResponse<StoreNotes>
        if let original {
            result = try await client.patch(path: "/v1/appStoreVersionLocalizations/\(original.id)", body: body)
        } else {
            result = try await client.post(path: "/v1/appStoreVersionLocalizations", body: body)
        }
        return result.data
    }
}

nonisolated private struct LocalizationWrite: Encodable, Sendable {
    let data: Resource
    struct Resource: Encodable {
        let type = "appStoreVersionLocalizations"
        let id: String?
        let attributes: [String: String?]
        let relationships: [String: APIRelationship]?
    }
}

nonisolated struct StoreBuild: Decodable, Identifiable, Sendable {
    let id: String
    var attributes: Attributes
    var relationships: Relationships? = nil
    var train: Train.Attributes? = nil

    struct Attributes: Decodable, Sendable {
        let version: String
        let processingState: String
        var expired: Bool
        let buildAudienceType: String?
        let uploadedDate: String?
        let expirationDate: String?
    }
    struct Relationships: Decodable, Sendable { let preReleaseVersion: APIRelationship? }
    struct Train: Decodable, Sendable {
        let id: String
        let attributes: Attributes
        struct Attributes: Decodable, Sendable {
            let version: String
            let platform: String
        }
    }

    var platform: AppBuild.Platform? {
        train.flatMap { AppBuild.Platform(rawValue: $0.platform) }
    }

    func eligible(for version: StoreVersion) -> Bool {
        train?.platform == version.attributes.platform && train?.version == version.attributes.versionString &&
        attributes.processingState == "VALID" && !attributes.expired && attributes.buildAudienceType != "INTERNAL_ONLY"
    }
}

nonisolated private struct BuildPage: Decodable, Sendable {
    let data: [StoreBuild]
    let included: [StoreBuild.Train]?
    let links: APIPaginationLinks?
}

extension AppStoreConnectAPI {
    func storeBuilds(appID: String) async throws -> [StoreBuild] {
        var page: BuildPage = try await client.get(path: "/v1/builds", queryItems: [
            .init(name: "filter[app]", value: appID), .init(name: "include", value: "preReleaseVersion"),
            .init(name: "sort", value: "-uploadedDate"), .init(name: "limit", value: "200")
        ])
        var result = [StoreBuild]()
        while true {
            let trains = Dictionary(grouping: page.included ?? [], by: \.id)
            for var build in page.data {
                if let id = build.relationships?.preReleaseVersion?.data?.id { build.train = trains[id]?.first?.attributes }
                result.append(build)
            }
            guard let next = page.links?.next.flatMap(URL.init(string:)) else { return result }
            try Task.checkCancellation()
            page = try await client.get(url: next)
        }
    }

    func updateVersion(id: String, buildID: String?, releaseType: String?) async throws {
        let request = StoreWrite(data: .init(type: "appStoreVersions", id: id,
            attributes: releaseType.map { ["releaseType": $0] } ?? [:],
            relationships: buildID.map { ["build": .init(data: .init(type: "builds", id: $0))] }))
        let _: APIResponse<StoreVersion> = try await client.patch(path: "/v1/appStoreVersions/\(id)", body: request)
    }

    func releaseVersion(id: String) async throws {
        let request = StoreWrite(data: .init(type: "appStoreVersionReleaseRequests",
            relationships: ["appStoreVersion": .init(data: .init(type: "appStoreVersions", id: id))]))
        let _: APIResponse<APIResourceIdentifier> = try await client.post(path: "/v1/appStoreVersionReleaseRequests", body: request)
    }

    func expireBuild(id: String) async throws {
        let body = Expiration(data: .init(id: id))
        let _: APIResponse<StoreBuild> = try await client.patch(path: "/v1/builds/\(id)", body: body)
    }

    nonisolated private struct Expiration: Encodable, Sendable {
        let data: Resource
        struct Resource: Encodable {
            let type = "builds"
            let id: String
            let attributes = ["expired": true]
        }
    }
}

nonisolated private struct ReviewItem: Decodable, Sendable {
    let relationships: Relationships?
    struct Relationships: Decodable { let appStoreVersion: APIRelationship? }
}

nonisolated private struct SubmitReview: Encodable, Sendable {
    let data: Resource
    struct Resource: Encodable {
        let id: String
        let type = "reviewSubmissions"
        let attributes = ["submitted": true]
    }
}

nonisolated private struct ReviewConflict: LocalizedError {
    var errorDescription: String? { String(localized: "Check the existing submission in App Store Connect before continuing.") }
}

extension AppStoreConnectAPI {
    private func reviewItems(_ id: String) async throws -> [ReviewItem] {
        try await getAllPages(path: "/v1/reviewSubmissions/\(id)/items",
                              queryItems: [.init(name: "include", value: "appStoreVersion")])
    }

    func submitVersion(appID: String, version: StoreVersion) async throws {
        let platform = version.attributes.platform
        let drafts: [APIResourceIdentifier] = try await getAllPages(path: "/v1/reviewSubmissions", queryItems: [
            .init(name: "filter[app]", value: appID), .init(name: "filter[platform]", value: platform),
            .init(name: "filter[state]", value: "READY_FOR_REVIEW")
        ])
        guard drafts.count <= 1 else { throw ReviewConflict() }
        let submission: APIResourceIdentifier
        if let existing = drafts.first {
            submission = existing
        } else {
            let body = StoreWrite(data: .init(type: "reviewSubmissions", attributes: ["platform": platform],
                relationships: ["app": .init(data: .init(type: "apps", id: appID))]))
            let result: APIResponse<APIResourceIdentifier> = try await client.post(path: "/v1/reviewSubmissions", body: body)
            submission = result.data
        }
        var items = try await reviewItems(submission.id)
        if items.isEmpty {
            let body = StoreWrite(data: .init(type: "reviewSubmissionItems", relationships: [
                "reviewSubmission": .init(data: submission),
                "appStoreVersion": .init(data: .init(type: "appStoreVersions", id: version.id))
            ]))
            let _: APIResponse<APIResourceIdentifier> = try await client.post(path: "/v1/reviewSubmissionItems", body: body)
            items = try await reviewItems(submission.id)
        }
        guard items.count == 1, items.first?.relationships?.appStoreVersion?.data?.id == version.id else {
            throw ReviewConflict()
        }
        let body = SubmitReview(data: .init(id: submission.id))
        let _: APIResponse<APIResourceIdentifier> = try await client.patch(path: "/v1/reviewSubmissions/\(submission.id)", body: body)
    }
}
