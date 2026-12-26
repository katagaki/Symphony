import Foundation

actor AppStoreConnectAPI {
    let client: APIClient
    private var productIDByAppID: [String: String] = [:]
    private var cachedXcodeVersions: [CiXcodeVersion]?
    private var cachedMacOsVersionsByXcodeID: [String: [CiMacOsVersion]] = [:]

    private static let workflowFields = "name,description,lastModifiedDate,isEnabled,isLockedForEditing,clean,containerFilePath,repository"
    private static let buildRunFields = "number,createdDate,startedDate,finishedDate,sourceCommit,executionProgress,completionStatus,isPullRequestBuild,workflow,sourceBranchOrTag"

    init(client: APIClient) {
        self.client = client
    }

    private func getAllPages<T: Decodable & Sendable>(path: String, queryItems: [URLQueryItem]) async throws -> [T] {
        var response: APIListResponse<T> = try await client.get(path: path, queryItems: queryItems)
        var items = response.data
        while let next = response.links?.next.flatMap(URL.init(string:)) {
            response = try await client.get(url: next)
            items += response.data
        }
        return items
    }

    // MARK: - Apps

    func listApps() async throws -> [CiApp] {
        let response: APIListResponse<CiApp> = try await client.get(
            path: "/v1/apps",
            queryItems: [URLQueryItem(name: "fields[apps]", value: "name,bundleId"),
                         URLQueryItem(name: "limit", value: "200")]
        )
        return response.data
    }

    // MARK: - CI Products

    func getCiProduct(forAppID appID: String) async throws -> CiProduct {
        let response: APIResponse<CiProduct> = try await client.get(
            path: "/v1/apps/\(appID)/ciProduct",
            queryItems: [URLQueryItem(name: "fields[ciProducts]", value: "name,createdDate,productType")]
        )
        productIDByAppID[appID] = response.data.id
        return response.data
    }

    /// Returns the cached Xcode Cloud product ID for an app, fetching it only if unknown.
    func getCiProductID(forAppID appID: String) async throws -> String {
        if let cached = productIDByAppID[appID] {
            return cached
        }
        return try await getCiProduct(forAppID: appID).id
    }

    /// Fetches all app-type Xcode Cloud products in a single paginated request and caches
    /// the app ID -> product ID mapping so callers avoid N per-app product lookups.
    func listCiProductsByAppID() async throws -> [String: String] {
        var mapping: [String: String] = [:]
        var response: APIListResponse<CiProduct> = try await client.get(
            path: "/v1/ciProducts",
            queryItems: [
                URLQueryItem(name: "filter[productType]", value: "APP"),
                URLQueryItem(name: "include", value: "app"),
                URLQueryItem(name: "fields[ciProducts]", value: "name,productType,app"),
                URLQueryItem(name: "fields[apps]", value: "bundleId"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        while true {
            for product in response.data {
                if let appID = product.relationships?.app?.data?.id {
                    mapping[appID] = product.id
                }
            }
            guard let nextString = response.links?.next, let nextURL = URL(string: nextString) else {
                break
            }
            response = try await client.get(url: nextURL)
        }
        productIDByAppID = mapping
        return mapping
    }

    // MARK: - Workflows

    func listWorkflows(forProductID productID: String) async throws -> [CiWorkflow] {
        let response: APIListResponse<CiWorkflow> = try await client.get(
            path: "/v1/ciProducts/\(productID)/workflows",
            queryItems: [
                URLQueryItem(name: "include", value: "repository"),
                URLQueryItem(name: "fields[ciWorkflows]", value: Self.workflowFields),
                URLQueryItem(name: "fields[scmRepositories]", value: "repositoryName"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        return response.data
    }

    func getWorkflow(id: String) async throws -> CiWorkflow {
        let response: APIResponse<CiWorkflow> = try await client.get(
            path: "/v1/ciWorkflows/\(id)",
            queryItems: [
                URLQueryItem(name: "include", value: "repository"),
                URLQueryItem(name: "fields[ciWorkflows]", value: Self.workflowFields),
                URLQueryItem(name: "fields[scmRepositories]", value: "repositoryName")
            ]
        )
        return response.data
    }

    func getWorkflowRepositoryID(workflowID: String) async throws -> String? {
        let workflow = try await getWorkflow(id: workflowID)
        return workflow.relationships?.repository?.data?.id
    }

    /// Fetches the full workflow configuration (actions, start conditions, environment, repository).
    func getWorkflowDetail(id: String) async throws -> CiWorkflowDetail {
        let response: WorkflowDetailResponse = try await client.get(
            path: "/v1/ciWorkflows/\(id)",
            queryItems: [
                URLQueryItem(name: "include", value: "xcodeVersion,macOsVersion,repository"),
                URLQueryItem(name: "fields[ciXcodeVersions]", value: "version,name"),
                URLQueryItem(name: "fields[ciMacOsVersions]", value: "version,name"),
                URLQueryItem(name: "fields[scmRepositories]", value: "ownerName,repositoryName,httpCloneUrl")
            ]
        )
        var xcodeVersion: CiXcodeVersion?
        var macOsVersion: CiMacOsVersion?
        var repository: ScmRepository?
        for item in response.included {
            switch item {
            case .xcodeVersion(let value): xcodeVersion = value
            case .macOsVersion(let value): macOsVersion = value
            case .repository(let value): repository = value
            case .other: break
            }
        }
        return CiWorkflowDetail(
            workflow: response.data,
            xcodeVersion: xcodeVersion,
            macOsVersion: macOsVersion,
            repository: repository
        )
    }

    func setWorkflowEnabled(id: String, isEnabled: Bool) async throws -> CiWorkflow {
        let request = CiWorkflowUpdateRequest(
            id: id,
            attributes: .init(isEnabled: isEnabled)
        )
        return try await updateWorkflow(id: id, request: request)
    }

    func updateWorkflow(id: String, request: CiWorkflowUpdateRequest) async throws -> CiWorkflow {
        let response: APIResponse<CiWorkflow> = try await client.patch(
            path: "/v1/ciWorkflows/\(id)",
            body: request
        )
        return response.data
    }

    func createWorkflow(request: CiWorkflowCreateRequest) async throws -> CiWorkflow {
        let response: APIResponse<CiWorkflow> = try await client.post(
            path: "/v1/ciWorkflows",
            body: request
        )
        return response.data
    }

    func deleteWorkflow(id: String) async throws {
        try await client.delete(path: "/v1/ciWorkflows/\(id)")
    }

    // MARK: - Environments & Repositories

    func listXcodeVersions() async throws -> [CiXcodeVersion] {
        if let cachedXcodeVersions {
            return cachedXcodeVersions
        }
        let response: APIListResponse<CiXcodeVersion> = try await client.get(
            path: "/v1/ciXcodeVersions",
            queryItems: [
                URLQueryItem(name: "fields[ciXcodeVersions]", value: "version,name"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        cachedXcodeVersions = response.data
        return response.data
    }

    func listMacOsVersions(forXcodeVersionID xcodeVersionID: String) async throws -> [CiMacOsVersion] {
        if let cached = cachedMacOsVersionsByXcodeID[xcodeVersionID] {
            return cached
        }
        let response: APIListResponse<CiMacOsVersion> = try await client.get(
            path: "/v1/ciXcodeVersions/\(xcodeVersionID)/macOsVersions",
            queryItems: [
                URLQueryItem(name: "fields[ciMacOsVersions]", value: "version,name"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        cachedMacOsVersionsByXcodeID[xcodeVersionID] = response.data
        return response.data
    }

    func listPrimaryRepositories(forProductID productID: String) async throws -> [ScmRepository] {
        let response: APIListResponse<ScmRepository> = try await client.get(
            path: "/v1/ciProducts/\(productID)/primaryRepositories",
            queryItems: [
                URLQueryItem(name: "fields[scmRepositories]", value: "ownerName,repositoryName,httpCloneUrl"),
                URLQueryItem(name: "limit", value: "50")
            ]
        )
        return response.data
    }

    // MARK: - Build Runs

    func listBuildRuns(forProductID productID: String, limit: Int = 50) async throws -> [CiBuildRun] {
        let response: APIListResponse<CiBuildRun> = try await client.get(
            path: "/v1/ciProducts/\(productID)/buildRuns",
            queryItems: [
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "sort", value: "-number"),
                URLQueryItem(name: "fields[ciBuildRuns]", value: Self.buildRunFields)
            ]
        )
        return response.data
    }

    func listBuildRuns(forWorkflowID workflowID: String, limit: Int = 25) async throws -> (runs: [CiBuildRun], branchNames: [String: String]) {
        let response: APIListResponseWithIncludes<CiBuildRun, GitReference> = try await client.get(
            path: "/v1/ciWorkflows/\(workflowID)/buildRuns",
            queryItems: [
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "sort", value: "-number"),
                URLQueryItem(name: "include", value: "sourceBranchOrTag"),
                URLQueryItem(name: "fields[ciBuildRuns]", value: Self.buildRunFields),
                URLQueryItem(name: "fields[scmGitReferences]", value: "name,kind")
            ]
        )
        // Map git reference ID → branch/tag name
        var branchNames: [String: String] = [:]
        let refsByID = Dictionary(
            response.included.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for buildRun in response.data {
            if let refID = buildRun.relationships?.sourceBranchOrTag?.data?.id,
               let ref = refsByID[refID] {
                branchNames[buildRun.id] = ref.attributes.name
            }
        }
        return (response.data, branchNames)
    }

    /// The most recent build run for a known Xcode Cloud product, fetched in a single request.
    func latestBuildRun(forProductID productID: String) async throws -> CiBuildRun? {
        try await listBuildRuns(forProductID: productID, limit: 1).first
    }

    /// The most recently created build run across all of an app's workflows.
    /// Returns nil when the app has Xcode Cloud set up but no builds yet; throws
    /// `APIError.notFound` when the app has no Xcode Cloud product.
    func latestBuildRun(forAppID appID: String) async throws -> CiBuildRun? {
        let productID = try await getCiProductID(forAppID: appID)
        return try await latestBuildRun(forProductID: productID)
    }

    func getBuildRun(id: String) async throws -> CiBuildRun {
        let response: APIResponse<CiBuildRun> = try await client.get(
            path: "/v1/ciBuildRuns/\(id)",
            queryItems: [URLQueryItem(name: "fields[ciBuildRuns]", value: Self.buildRunFields)]
        )
        return response.data
    }

    func startBuildRun(workflowID: String, gitReferenceID: String) async throws -> CiBuildRun {
        let body = StartBuildRunRequest(
            data: .init(
                type: "ciBuildRuns",
                relationships: .init(
                    workflow: .init(data: .init(type: "ciWorkflows", id: workflowID)),
                    sourceBranchOrTag: .init(data: .init(type: "scmGitReferences", id: gitReferenceID)),
                    pullRequest: nil
                )
            )
        )
        let response: APIResponse<CiBuildRun> = try await client.post(
            path: "/v1/ciBuildRuns", body: body
        )
        return response.data
    }

    func startBuildRun(workflowID: String, pullRequestID: String) async throws -> CiBuildRun {
        let body = StartBuildRunRequest(
            data: .init(
                type: "ciBuildRuns",
                relationships: .init(
                    workflow: .init(data: .init(type: "ciWorkflows", id: workflowID)),
                    sourceBranchOrTag: nil,
                    pullRequest: .init(data: .init(type: "scmPullRequests", id: pullRequestID))
                )
            )
        )
        let response: APIResponse<CiBuildRun> = try await client.post(
            path: "/v1/ciBuildRuns", body: body
        )
        return response.data
    }

    func cancelBuildRun(id: String) async throws {
        // TODO: Does not work, may need to wait for an official API
        try await client.delete(path: "/v1/ciBuildRuns/\(id)")
    }

    // MARK: - Builds

    private static let buildQueryItems = [
        URLQueryItem(name: "fields[builds]",
                     value: "uploadedDate,processingState,iconAssetToken,preReleaseVersion"),
        URLQueryItem(name: "include", value: "preReleaseVersion"),
        URLQueryItem(name: "fields[preReleaseVersions]", value: "platform")
    ]

    /// The most recently uploaded processed build of an app, preferring iOS builds so that
    /// multiplatform apps show their iOS icon. Falls back to the newest build of any platform.
    func latestProcessedBuild(forAppID appID: String) async throws -> AppBuild? {
        let response: APIListResponseWithIncludes<AppBuild, PreReleaseVersion> = try await client.get(
            path: "/v1/builds",
            queryItems: [URLQueryItem(name: "filter[app]", value: appID),
                         URLQueryItem(name: "filter[processingState]", value: "VALID"),
                         URLQueryItem(name: "sort", value: "-uploadedDate"),
                         URLQueryItem(name: "limit", value: "20")] + Self.buildQueryItems
        )
        let builds = Self.resolvingPlatforms(response)
        return builds.first { $0.platform == .iOS } ?? builds.first
    }

    /// The builds an Xcode Cloud build run uploaded; empty when the run had no archive action.
    func listBuilds(forBuildRunID buildRunID: String) async throws -> [AppBuild] {
        let response: APIListResponseWithIncludes<AppBuild, PreReleaseVersion> = try await client.get(
            path: "/v1/ciBuildRuns/\(buildRunID)/builds",
            queryItems: Self.buildQueryItems
        )
        return Self.resolvingPlatforms(response)
    }

    private static func resolvingPlatforms(
        _ response: APIListResponseWithIncludes<AppBuild, PreReleaseVersion>
    ) -> [AppBuild] {
        let platformsByID = Dictionary(
            response.included.map { ($0.id, $0.attributes.platform) },
            uniquingKeysWith: { first, _ in first }
        )
        return response.data.map { build in
            var build = build
            if let versionID = build.relationships?.preReleaseVersion?.data?.id,
               let platform = platformsByID[versionID] ?? nil {
                build.platform = AppBuild.Platform(rawValue: platform)
            }
            return build
        }
    }

    func hasBudgetForBackgroundRequests() async -> Bool {
        await client.hasBudgetForBackgroundRequests()
    }

    // MARK: - Build Actions

    func listBuildActions(forBuildRunID buildRunID: String) async throws -> [CiBuildAction] {
        let response: APIListResponse<CiBuildAction> = try await client.get(
            path: "/v1/ciBuildRuns/\(buildRunID)/actions",
            queryItems: [
                URLQueryItem(name: "fields[ciBuildActions]", value: "name,actionType,executionProgress,completionStatus,startedDate,finishedDate,issueCounts")
            ]
        )
        return response.data
    }

    // MARK: - Issues

    func listIssues(forBuildActionID actionID: String) async throws -> [CiIssue] {
        let response: APIListResponse<CiIssue> = try await client.get(
            path: "/v1/ciBuildActions/\(actionID)/issues",
            queryItems: [
                URLQueryItem(name: "fields[ciIssues]", value: "issueType,message,fileSource,category"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        return response.data
    }

    // MARK: - Artifacts

    func listArtifacts(forBuildActionID actionID: String) async throws -> [CiArtifact] {
        let response: APIListResponse<CiArtifact> = try await client.get(
            path: "/v1/ciBuildActions/\(actionID)/artifacts",
            queryItems: [
                URLQueryItem(name: "fields[ciArtifacts]", value: "fileName,fileSize,downloadUrl"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        return response.data
    }

    func downloadArtifact(url: URL) async throws -> Data {
        try await client.getData(url: url)
    }

    // MARK: - Git References

    func listGitReferences(forRepositoryID repoID: String) async throws -> [GitReference] {
        try await getAllPages(
            path: "/v1/scmRepositories/\(repoID)/gitReferences",
            queryItems: [
                URLQueryItem(name: "fields[scmGitReferences]", value: "name,kind,isDeleted"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
    }

    // MARK: - Pull Requests

    func listPullRequests(forRepositoryID repoID: String) async throws -> [ScmPullRequest] {
        try await getAllPages(
            path: "/v1/scmRepositories/\(repoID)/pullRequests",
            queryItems: [
                URLQueryItem(name: "fields[scmPullRequests]", value: "title,number,webUrl,sourceBranchName,destinationBranchName,isClosed,isCrossRepository"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
    }
}

// MARK: - Request Bodies

nonisolated struct StartBuildRunRequest: Encodable, Sendable {
    let data: RequestData

    nonisolated struct RequestData: Encodable, Sendable {
        let type: String
        let relationships: Relationships
    }

    nonisolated struct Relationships: Encodable, Sendable {
        let workflow: Relationship
        let sourceBranchOrTag: Relationship?
        let pullRequest: Relationship?
    }

    nonisolated struct Relationship: Encodable, Sendable {
        let data: ResourceIdentifier
    }

    nonisolated struct ResourceIdentifier: Encodable, Sendable {
        let type: String
        let id: String
    }
}

/// Represents a tri-state JSON:API PATCH field: omit from payload, explicitly clear with `null`, or set to a value.
nonisolated enum PatchValue<T: Encodable & Sendable>: Sendable {
    case omit
    case null
    case value(T)

    func encode<K: CodingKey>(to container: inout KeyedEncodingContainer<K>, forKey key: K) throws {
        switch self {
        case .omit:
            break
        case .null:
            try container.encodeNil(forKey: key)
        case .value(let value):
            try container.encode(value, forKey: key)
        }
    }
}

nonisolated struct CiWorkflowUpdateRequest: Encodable, Sendable {
    let data: RequestData

    init(id: String, attributes: Attributes, relationships: Relationships? = nil) {
        self.data = RequestData(
            type: "ciWorkflows",
            id: id,
            attributes: attributes,
            relationships: relationships
        )
    }

    nonisolated struct RequestData: Encodable, Sendable {
        let type: String
        let id: String
        let attributes: Attributes
        let relationships: Relationships?
    }

    nonisolated struct Attributes: Encodable, Sendable {
        var name: String?
        var description: String?
        var isEnabled: Bool?
        var isLockedForEditing: Bool?
        var clean: Bool?
        var containerFilePath: String?
        var actions: [CiAction]?
        var branchStartCondition: PatchValue<CiBranchStartCondition> = .omit
        var tagStartCondition: PatchValue<CiTagStartCondition> = .omit
        var pullRequestStartCondition: PatchValue<CiPullRequestStartCondition> = .omit
        var scheduledStartCondition: PatchValue<CiScheduledStartCondition> = .omit

        enum CodingKeys: String, CodingKey {
            case name, description, isEnabled, isLockedForEditing, clean, containerFilePath, actions
            case branchStartCondition, tagStartCondition, pullRequestStartCondition, scheduledStartCondition
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(name, forKey: .name)
            try container.encodeIfPresent(description, forKey: .description)
            try container.encodeIfPresent(isEnabled, forKey: .isEnabled)
            try container.encodeIfPresent(isLockedForEditing, forKey: .isLockedForEditing)
            try container.encodeIfPresent(clean, forKey: .clean)
            try container.encodeIfPresent(containerFilePath, forKey: .containerFilePath)
            try container.encodeIfPresent(actions, forKey: .actions)
            try branchStartCondition.encode(to: &container, forKey: .branchStartCondition)
            try tagStartCondition.encode(to: &container, forKey: .tagStartCondition)
            try pullRequestStartCondition.encode(to: &container, forKey: .pullRequestStartCondition)
            try scheduledStartCondition.encode(to: &container, forKey: .scheduledStartCondition)
        }
    }

    nonisolated struct Relationships: Encodable, Sendable {
        var xcodeVersion: Relationship?
        var macOsVersion: Relationship?

        nonisolated struct Relationship: Encodable, Sendable {
            let data: APIResourceIdentifier
        }
    }
}

nonisolated struct CiWorkflowCreateRequest: Encodable, Sendable {
    let data: RequestData

    init(attributes: Attributes, relationships: Relationships) {
        self.data = RequestData(
            type: "ciWorkflows",
            attributes: attributes,
            relationships: relationships
        )
    }

    nonisolated struct RequestData: Encodable, Sendable {
        let type: String
        let attributes: Attributes
        let relationships: Relationships
    }

    nonisolated struct Attributes: Encodable, Sendable {
        var name: String
        var description: String
        var isEnabled: Bool
        var isLockedForEditing: Bool
        var clean: Bool
        var containerFilePath: String
        var actions: [CiAction]
        var branchStartCondition: CiBranchStartCondition?
        var tagStartCondition: CiTagStartCondition?
        var pullRequestStartCondition: CiPullRequestStartCondition?
        var scheduledStartCondition: CiScheduledStartCondition?
    }

    nonisolated struct Relationships: Encodable, Sendable {
        let xcodeVersion: Relationship
        let macOsVersion: Relationship
        let product: Relationship
        let repository: Relationship

        nonisolated struct Relationship: Encodable, Sendable {
            let data: APIResourceIdentifier
        }
    }
}

private nonisolated struct WorkflowDetailResponse: Decodable, Sendable {
    let data: CiWorkflow
    let included: [IncludedResource]

    enum CodingKeys: String, CodingKey {
        case data, included
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decode(CiWorkflow.self, forKey: .data)
        included = (try? container.decode([IncludedResource].self, forKey: .included)) ?? []
    }

    nonisolated enum IncludedResource: Decodable, Sendable {
        case xcodeVersion(CiXcodeVersion)
        case macOsVersion(CiMacOsVersion)
        case repository(ScmRepository)
        case other

        private enum TypeKey: String, CodingKey {
            case type
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: TypeKey.self)
            let type = try container.decode(String.self, forKey: .type)
            switch type {
            case "ciXcodeVersions":
                self = .xcodeVersion(try CiXcodeVersion(from: decoder))
            case "ciMacOsVersions":
                self = .macOsVersion(try CiMacOsVersion(from: decoder))
            case "scmRepositories":
                self = .repository(try ScmRepository(from: decoder))
            default:
                self = .other
            }
        }
    }
}
