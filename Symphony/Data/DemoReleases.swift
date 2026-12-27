extension DemoData {
    static let storeVersions: [StoreVersion] = [
        .init(id: "ios-draft", attributes: .init(platform: "IOS", versionString: "1.2",
            appVersionState: "PREPARE_FOR_SUBMISSION")),
        .init(id: "ios-current", attributes: .init(platform: "IOS", versionString: "1.1",
            appVersionState: "READY_FOR_DISTRIBUTION"),
            relationships: .init(build: .init(data: .init(type: "builds", id: "42")))),
        .init(id: "ios-1.0.1", attributes: .init(platform: "IOS", versionString: "1.0.1",
            appVersionState: "REPLACED_WITH_NEW_VERSION")),
        .init(id: "ios-1.0", attributes: .init(platform: "IOS", versionString: "1.0",
            appVersionState: "REPLACED_WITH_NEW_VERSION")),
        .init(id: "mac-approved", attributes: .init(platform: "MAC_OS", versionString: "1.1",
            appVersionState: "PENDING_DEVELOPER_RELEASE", releaseType: "MANUAL"),
            relationships: .init(build: .init(data: .init(type: "builds", id: "41")))),
        .init(id: "mac-current", attributes: .init(platform: "MAC_OS", versionString: "1.0",
            appVersionState: "READY_FOR_DISTRIBUTION")),
        .init(id: "tv-current", attributes: .init(platform: "TV_OS", versionString: "1.0",
            appVersionState: "READY_FOR_DISTRIBUTION"))
    ]

    static let storeBuilds: [StoreBuild] = ["45", "44", "43", "42", "41"].map { number in
        .init(id: number, attributes: .init(version: number,
            processingState: number == "45" ? "PROCESSING" : "VALID", expired: false,
            buildAudienceType: number == "43" ? "INTERNAL_ONLY" : "APP_STORE_ELIGIBLE",
            uploadedDate: "2026-11-20T10:00:00Z", expirationDate: "2027-02-18T10:00:00Z"),
            train: .init(version: ["41", "42"].contains(number) ? "1.1" : "1.2",
                         platform: number == "41" ? "MAC_OS" : "IOS"))
    }
}
