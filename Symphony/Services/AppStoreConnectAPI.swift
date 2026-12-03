import Foundation

actor AppStoreConnectAPI {
    let client: APIClient
    private var productIDByAppID: [String: String] = [:]

    private static let workflowFields = "name,description,lastModifiedDate,isEnabled,isLockedForEditing,repository"
    private static let buildRunFields = "number,createdDate,startedDate,finishedDate,sourceCommit,executionProgress,completionStatus,isPullRequestBuild,workflow,sourceBranchOrTag"

    init(client: APIClient) {
        self.client = client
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
        let response: APIListResponse<GitReference> = try await client.get(
            path: "/v1/scmRepositories/\(repoID)/gitReferences",
            queryItems: [
                URLQueryItem(name: "fields[scmGitReferences]", value: "name,kind,isDeleted"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        return response.data
    }

    // MARK: - Pull Requests

    func listPullRequests(forRepositoryID repoID: String) async throws -> [ScmPullRequest] {
        let response: APIListResponse<ScmPullRequest> = try await client.get(
            path: "/v1/scmRepositories/\(repoID)/pullRequests",
            queryItems: [
                URLQueryItem(name: "fields[scmPullRequests]", value: "title,number,webUrl,sourceBranchName,destinationBranchName,isClosed,isCrossRepository"),
                URLQueryItem(name: "limit", value: "200")
            ]
        )
        return response.data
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
