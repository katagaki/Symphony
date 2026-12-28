import Foundation

enum DemoData {

    // MARK: - Accounts

    #if DEBUG && ATELIER_SCREENSHOTS
    static let railwayLog = sample(
        """
        Abydos Rail · iOS · Build #5
        main · Update the train timetable

        [+00s]  Prepare workspace
        [+03s]  Load 12 stations on the school line
        [+04s]  Check 38 scheduled departures
        [+05s]  Validate station identifiers

        [+07s]  Compile StationList.swift
        [+08s]  Compile RoutePlanner.swift
        [+10s]  Compile TransferCard.swift
        [+12s]  Compile ArrivalBoard.swift
        [+14s]  Compile OfflineMaps.swift

        [+19s]  Copy station maps
        [+21s]  Copy timetable.json
        [+22s]  Localize en, ja
        [+25s]  Link Abydos Rail
        [+28s]  Validate app bundle

        Build succeeded in 28 seconds
        0 errors · 0 warnings
        """,
        """
        アビドス鉄道 · iOS · ビルド #5
        main · 列車の時刻表を更新

        [+00s]  ワークスペースを準備
        [+03s]  学園線の12駅を読み込み
        [+04s]  38本の出発時刻を確認
        [+05s]  駅の識別子を検証

        [+07s]  StationList.swift をコンパイル
        [+08s]  RoutePlanner.swift をコンパイル
        [+10s]  TransferCard.swift をコンパイル
        [+12s]  ArrivalBoard.swift をコンパイル
        [+14s]  OfflineMaps.swift をコンパイル

        [+19s]  駅構内図をコピー
        [+21s]  timetable.json をコピー
        [+22s]  英語と日本語のリソースを追加
        [+25s]  アビドス鉄道をリンク
        [+28s]  Appバンドルを検証

        ビルド成功（28秒）
        エラー0件 · 警告0件
        """
    )

    static func sample(_ en: String, _ ja: String) -> String {
        Locale.preferredLanguages.first?.hasPrefix("ja") == true ? ja : en
    }

    static let accounts: [Account] = [
        Account(name: sample("Millennium", "ミレニアム"), issuerID: "demo-001", keyID: "SAMPLE0001", privateKey: ""),
        Account(name: sample("Trinity Club", "トリニティ部活連合"), issuerID: "demo-002", keyID: "SAMPLE0002", privateKey: ""),
        Account(name: sample("Abydos Office", "アビドス事務局"), issuerID: "demo-003", keyID: "SAMPLE0003", privateKey: ""),
    ]

    static let apps: [CiApp] = [
        CiApp(id: "demo-app-xenon", attributes: .init(name: sample("Abydos Rail", "アビドス鉄道"), bundleId: "example.school.xenon")),
        CiApp(id: "demo-app-amethyst", attributes: .init(name: sample("Tea Party", "ティーパーティー"), bundleId: "example.school.amethyst")),
        CiApp(id: "demo-app-dahlia", attributes: .init(name: sample("Café Menu", "カフェの献立"), bundleId: "example.school.dahlia")),
        CiApp(id: "demo-app-sirius", attributes: .init(name: sample("Star Club", "星空研究部"), bundleId: "example.school.sirius")),
        CiApp(id: "demo-app-oboro", attributes: .init(name: sample("Club Radio", "放送部ラジオ"), bundleId: "example.school.oboro")),
        CiApp(id: "demo-app-codezero", attributes: .init(name: sample("Game Lab", "ゲーム開発部"), bundleId: "example.school.codezero")),
        CiApp(id: "demo-app-kailua", attributes: .init(name: sample("Harbor Map", "港の地図"), bundleId: "example.school.kailua")),
    ]

    static let iconNames: [String: String] = [
        "example.school.xenon": "ClubRail",
        "example.school.amethyst": "ClubTea",
        "example.school.dahlia": "ClubCafe",
        "example.school.sirius": "ClubAstronomy",
        "example.school.oboro": "ClubRadio",
        "example.school.codezero": "ClubGames",
        "example.school.kailua": "ClubHarbor",
    ]
    #else
    static let accounts: [Account] = [
        Account(name: "Personal", issuerID: "demo-issuer-personal", keyID: "XXXXXXXXAB", privateKey: ""),
        Account(name: "Sparkle Apps", issuerID: "demo-issuer-sparkle", keyID: "XXXXXXXXCD", privateKey: ""),
        Account(name: "Beachside Consulting", issuerID: "demo-issuer-beachside", keyID: "XXXXXXXXEF", privateKey: ""),
    ]

    // MARK: - Apps

    static let apps: [CiApp] = [
        CiApp(id: "demo-app-xenon", attributes: .init(name: "Xenon", bundleId: "com.yorigami.xenon")),
        CiApp(id: "demo-app-amethyst", attributes: .init(name: "Amethyst", bundleId: "com.yorigami.amethyst")),
        CiApp(id: "demo-app-dahlia", attributes: .init(name: "Dahlia", bundleId: "com.yorigami.dahlia")),
        CiApp(id: "demo-app-sirius", attributes: .init(name: "Sirius", bundleId: "com.yorigami.sirius")),
        CiApp(id: "demo-app-oboro", attributes: .init(name: "Oboro", bundleId: "com.yorigami.oboro")),
        CiApp(id: "demo-app-codezero", attributes: .init(name: "Code Zero", bundleId: "com.yorigami.codezero")),
        CiApp(id: "demo-app-kailua", attributes: .init(name: "Kailua", bundleId: "com.yorigami.kailua")),
    ]

    // MARK: - Icon Names

    static let iconNames: [String: String] = [
        "com.yorigami.xenon": "App.Xenon",
        "com.yorigami.amethyst": "App.Amethyst",
        "com.yorigami.dahlia": "App.Dahlia",
        "com.yorigami.sirius": "App.Sirius",
        "com.yorigami.oboro": "App.Oboro",
        "com.yorigami.codezero": "App.CodeZero",
        "com.yorigami.kailua": "App.Kailua",
    ]
    #endif

    static let playApps = apps.map {
        PlayApp(packageName: $0.attributes.bundleId, displayName: $0.attributes.name)
    }

    // MARK: - Workflows

    static func workflows(forAppID appID: String) -> [CiWorkflow] {
        switch appID {
        case "demo-app-xenon", "demo-app-amethyst", "demo-app-dahlia",
             "demo-app-sirius", "demo-app-oboro", "demo-app-codezero", "demo-app-kailua":
            return [
                CiWorkflow(
                    id: "\(appID)-workflow-ios",
                    attributes: .init(
                        name: "iOS",
                        description: "Build and test for iOS",
                        lastModifiedDate: "2026-03-01T10:00:00Z",
                        isEnabled: true,
                        isLockedForEditing: false
                    ),
                    relationships: nil
                ),
                CiWorkflow(
                    id: "\(appID)-workflow-macos",
                    attributes: .init(
                        name: "macOS",
                        description: "Build and test for macOS",
                        lastModifiedDate: "2026-03-01T10:00:00Z",
                        isEnabled: true,
                        isLockedForEditing: false
                    ),
                    relationships: nil
                ),
            ]
        default:
            return []
        }
    }

    // MARK: - Build Runs

    static func buildRuns(forWorkflowID workflowID: String) -> [CiBuildRun] {
        switch workflowID {
        case "demo-app-xenon-workflow-ios":
            return xenonIOSBuilds
        case "demo-app-xenon-workflow-macos":
            return xenonMacOSBuilds
        case "demo-app-amethyst-workflow-ios":
            return amethystIOSBuilds
        case "demo-app-amethyst-workflow-macos":
            return amethystMacOSBuilds
        case "demo-app-dahlia-workflow-ios":
            return dahliaIOSBuilds
        case "demo-app-dahlia-workflow-macos":
            return dahliaMacOSBuilds
        case "demo-app-sirius-workflow-ios":
            return siriusIOSBuilds
        case "demo-app-sirius-workflow-macos":
            return siriusMacOSBuilds
        case "demo-app-oboro-workflow-ios":
            return oboroIOSBuilds
        case "demo-app-oboro-workflow-macos":
            return oboroMacOSBuilds
        case "demo-app-codezero-workflow-ios":
            return codeZeroIOSBuilds
        case "demo-app-codezero-workflow-macos":
            return codeZeroMacOSBuilds
        case "demo-app-kailua-workflow-ios":
            return kailuaIOSBuilds
        case "demo-app-kailua-workflow-macos":
            return kailuaMacOSBuilds
        default:
            return []
        }
    }

    static func latestBuildRun(forAppID appID: String) -> CiBuildRun? {
        workflows(forAppID: appID)
            .flatMap { buildRuns(forWorkflowID: $0.id) }
            .max { ($0.attributes.createdDate ?? "") < ($1.attributes.createdDate ?? "") }
    }

    static func branchNames(forWorkflowID workflowID: String) -> [String: String] {
        var result: [String: String] = [:]
        for build in buildRuns(forWorkflowID: workflowID) {
            result[build.id] = "main"
        }
        return result
    }

    static let gitReferences: [GitReference] = [
        GitReference(id: "demo-ref-main", attributes: .init(name: "main", kind: .branch, isDeleted: false)),
        GitReference(id: "demo-ref-develop", attributes: .init(name: "develop", kind: .branch, isDeleted: false)),
        GitReference(id: "demo-ref-v1", attributes: .init(name: "v1.0.0", kind: .tag, isDeleted: false))
    ]

    static let pullRequests: [ScmPullRequest] = [
        ScmPullRequest(id: "demo-pr-12", attributes: .init(
            title: "Add dark mode", number: 12,
            sourceBranchName: "feature/dark-mode", isClosed: false
        ))
    ]

    // MARK: - Build Actions

    private static var allBuilds: [CiBuildRun] {
        xenonIOSBuilds + xenonMacOSBuilds
            + amethystIOSBuilds + amethystMacOSBuilds
            + dahliaIOSBuilds + dahliaMacOSBuilds
            + siriusIOSBuilds + siriusMacOSBuilds
            + oboroIOSBuilds + oboroMacOSBuilds
            + codeZeroIOSBuilds + codeZeroMacOSBuilds
            + kailuaIOSBuilds + kailuaMacOSBuilds
    }

    static func buildActions(forBuildRunID buildRunID: String) -> [CiBuildAction] {
        guard let build = allBuilds.first(where: { $0.id == buildRunID }) else {
            return []
        }
        #if DEBUG && ATELIER_SCREENSHOTS
        let buildTitle = sample("Build", "ビルド")
        let testTitle = sample("Test", "テスト")
        #else
        let buildTitle = "Build"
        let testTitle = "Test"
        #endif
        let isFailed = build.attributes.completionStatus == .failed
        let progress = build.attributes.executionProgress ?? .complete
        let actionStatus: CompletionStatus? = progress == .complete ? (isFailed ? .failed : .succeeded) : nil
        return [
            CiBuildAction(
                id: "\(buildRunID)-action-build",
                attributes: .init(
                    name: buildTitle,
                    actionType: "BUILD",
                    executionProgress: progress,
                    completionStatus: actionStatus,
                    startedDate: build.attributes.startedDate,
                    finishedDate: build.attributes.finishedDate,
                    issueCounts: isFailed
                        ? .init(analyzerWarnings: 0, errors: 1, testFailures: 0, warnings: 0)
                        : .init(analyzerWarnings: 0, errors: 0, testFailures: 0, warnings: 0)
                )
            ),
            CiBuildAction(
                id: "\(buildRunID)-action-test",
                attributes: .init(
                    name: testTitle,
                    actionType: "TEST",
                    executionProgress: progress,
                    completionStatus: actionStatus,
                    startedDate: build.attributes.startedDate,
                    finishedDate: build.attributes.finishedDate,
                    issueCounts: isFailed
                        ? .init(analyzerWarnings: 0, errors: 0, testFailures: 2, warnings: 0)
                        : .init(analyzerWarnings: 0, errors: 0, testFailures: 0, warnings: 0)
                )
            ),
        ]
    }

    // MARK: - Issues

    static func issues(forBuildActionID actionID: String) -> [CiIssue] {
        let buildRunID: String
        let isTestAction: Bool
        if actionID.hasSuffix("-action-build") {
            buildRunID = String(actionID.dropLast("-action-build".count))
            isTestAction = false
        } else if actionID.hasSuffix("-action-test") {
            buildRunID = String(actionID.dropLast("-action-test".count))
            isTestAction = true
        } else {
            return []
        }

        guard let build = allBuilds.first(where: { $0.id == buildRunID }),
              build.attributes.completionStatus == .failed else {
            return []
        }

        if isTestAction {
            #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
            return [
                CiIssue(
                    id: "\(actionID)-issue-1",
                    attributes: .init(
                        issueType: .testFailure,
                        message: sample("testOfflineMaps(): Expected 3 offline maps for the school line, found 2.",
                                        "testOfflineMaps(): 学園線のオフライン地図を3件取得するはずが、2件しか取得できませんでした。"),
                        fileSource: .init(path: "Tests/StationMapTests.swift", lineNumber: 56)
                    )
                ),
                CiIssue(
                    id: "\(actionID)-issue-2",
                    attributes: .init(
                        issueType: .testFailure,
                        message: sample("testTransferGate(): The east entrance is missing from the map of Abydos Station.",
                                        "testTransferGate(): アビドス駅の構内図に東口が表示されません。"),
                        fileSource: .init(path: "Tests/PlatformTests.swift", lineNumber: 92)
                    )
                ),
            ]
            #else
            return [
                CiIssue(
                    id: "\(actionID)-issue-1",
                    attributes: .init(
                        issueType: .testFailure,
                        message: "testImageCacheEviction(): XCTAssertEqual failed: (\"3\") is not equal to (\"0\")",
                        fileSource: .init(path: "Tests/ImageCacheTests.swift", lineNumber: 87)
                    )
                ),
                CiIssue(
                    id: "\(actionID)-issue-2",
                    attributes: .init(
                        issueType: .testFailure,
                        message: "testConcurrentAccess(): Asynchronous wait failed: Exceeded timeout of 5 seconds",
                        fileSource: .init(path: "Tests/ImageCacheTests.swift", lineNumber: 132)
                    )
                ),
            ]
            #endif
        }
        return [
            CiIssue(
                id: "\(actionID)-issue-1",
                attributes: .init(
                    issueType: .error,
                    message: "Cannot find 'ImageCacheConfiguration' in scope",
                    fileSource: .init(path: "Sources/Caching/ImageCache.swift", lineNumber: 42)
                )
            ),
        ]
    }

    // MARK: - Xenon Builds (5 each, 2 failed)

    private static let xenonIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "xenon-ios-1", number: 5, status: .succeeded,
                  date: "2026-03-10T14:00:00Z", message: "Update dependencies"),
        makeBuild(id: "xenon-ios-2", number: 4, status: .failed,
                  date: "2026-03-09T11:30:00Z", message: "Refactor networking layer"),
        makeBuild(id: "xenon-ios-3", number: 3, status: .succeeded,
                  date: "2026-03-08T09:00:00Z", message: "Add push notifications"),
        makeBuild(id: "xenon-ios-4", number: 2, status: .failed,
                  date: "2026-03-07T16:45:00Z", message: "Fix memory leak in image cache"),
        makeBuild(id: "xenon-ios-5", number: 1, status: .succeeded,
                  date: "2026-03-06T08:00:00Z", message: "Initial commit"),
    ]

    private static let xenonMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "xenon-macos-1", number: 5, status: .succeeded,
                  date: "2026-03-10T14:30:00Z", message: "Update dependencies"),
        makeBuild(id: "xenon-macos-2", number: 4, status: .failed,
                  date: "2026-03-09T12:00:00Z", message: "Refactor networking layer"),
        makeBuild(id: "xenon-macos-3", number: 3, status: .succeeded,
                  date: "2026-03-08T09:30:00Z", message: "Add push notifications"),
        makeBuild(id: "xenon-macos-4", number: 2, status: .failed,
                  date: "2026-03-07T17:00:00Z", message: "Fix memory leak in image cache"),
        makeBuild(id: "xenon-macos-5", number: 1, status: .succeeded,
                  date: "2026-03-06T08:30:00Z", message: "Initial commit"),
    ]

    // MARK: - Amethyst Builds (1 each)

    private static let amethystIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "amethyst-ios-1", number: 1, status: .succeeded,
                  date: "2026-03-10T10:00:00Z", message: "Initial release"),
    ]

    private static let amethystMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "amethyst-macos-1", number: 1, status: .succeeded,
                  date: "2026-03-10T10:30:00Z", message: "Initial release"),
    ]

    // MARK: - Dahlia Builds (3 each)

    private static let dahliaIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "dahlia-ios-1", number: 3, status: .succeeded,
                  date: "2026-03-10T15:00:00Z", message: "Improve accessibility"),
        makeBuild(id: "dahlia-ios-2", number: 2, status: .succeeded,
                  date: "2026-03-09T13:00:00Z", message: "Add dark mode support"),
        makeBuild(id: "dahlia-ios-3", number: 1, status: .succeeded,
                  date: "2026-03-08T10:00:00Z", message: "Initial commit"),
    ]

    private static let dahliaMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "dahlia-macos-1", number: 3, status: .succeeded,
                  date: "2026-03-10T15:30:00Z", message: "Improve accessibility"),
        makeBuild(id: "dahlia-macos-2", number: 2, status: .succeeded,
                  date: "2026-03-09T13:30:00Z", message: "Add dark mode support"),
        makeBuild(id: "dahlia-macos-3", number: 1, status: .succeeded,
                  date: "2026-03-08T10:30:00Z", message: "Initial commit"),
    ]

    // MARK: - Sirius Builds (latest running)

    private static let siriusIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "sirius-ios-1", number: 12, status: nil, progress: .running,
                  date: "2026-03-11T09:15:00Z", message: "Add constellation search"),
        makeBuild(id: "sirius-ios-2", number: 11, status: .succeeded,
                  date: "2026-03-10T16:00:00Z", message: "Improve star map rendering"),
        makeBuild(id: "sirius-ios-3", number: 10, status: .succeeded,
                  date: "2026-03-09T10:00:00Z", message: "Add widget support"),
    ]

    private static let siriusMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "sirius-macos-1", number: 11, status: .succeeded,
                  date: "2026-03-10T16:30:00Z", message: "Improve star map rendering"),
        makeBuild(id: "sirius-macos-2", number: 10, status: .succeeded,
                  date: "2026-03-09T10:30:00Z", message: "Add widget support"),
    ]

    // MARK: - Oboro Builds (latest failed)

    private static let oboroIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "oboro-ios-1", number: 7, status: .failed,
                  date: "2026-03-11T08:40:00Z", message: "Migrate journal entries to SwiftData"),
        makeBuild(id: "oboro-ios-2", number: 6, status: .succeeded,
                  date: "2026-03-10T12:00:00Z", message: "Add moon phase calendar"),
    ]

    private static let oboroMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "oboro-macos-1", number: 6, status: .succeeded,
                  date: "2026-03-10T12:30:00Z", message: "Add moon phase calendar"),
    ]

    // MARK: - Code Zero Builds (latest pending)

    private static let codeZeroIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "codezero-ios-1", number: 3, status: nil, progress: .pending,
                  date: "2026-03-11T09:30:00Z", message: "Add syntax highlighting themes"),
        makeBuild(id: "codezero-ios-2", number: 2, status: .succeeded,
                  date: "2026-03-10T11:00:00Z", message: "Support external keyboards"),
        makeBuild(id: "codezero-ios-3", number: 1, status: .succeeded,
                  date: "2026-03-09T09:00:00Z", message: "Initial commit"),
    ]

    private static let codeZeroMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "codezero-macos-1", number: 2, status: .succeeded,
                  date: "2026-03-10T11:30:00Z", message: "Support external keyboards"),
    ]

    // MARK: - Kailua Builds (all succeeded)

    private static let kailuaIOSBuilds: [CiBuildRun] = [
        makeBuild(id: "kailua-ios-1", number: 4, status: .succeeded,
                  date: "2026-03-10T17:00:00Z", message: "Add surf forecast alerts"),
        makeBuild(id: "kailua-ios-2", number: 3, status: .succeeded,
                  date: "2026-03-09T15:00:00Z", message: "Show tide charts"),
    ]

    private static let kailuaMacOSBuilds: [CiBuildRun] = [
        makeBuild(id: "kailua-macos-1", number: 4, status: .succeeded,
                  date: "2026-03-10T17:30:00Z", message: "Add surf forecast alerts"),
    ]

    // MARK: - Helpers

    private static func makeBuild(
        id: String, number: Int, status: CompletionStatus?,
        progress: ExecutionProgress = .complete,
        date: String, message: String
    ) -> CiBuildRun {
        #if DEBUG && ATELIER_SCREENSHOTS
        let subject = switch message {
        case "Update dependencies": sample("Update the train timetable", "列車の時刻表を更新")
        case "Refactor networking layer": sample("Cache the station maps", "駅構内図をキャッシュ")
        case "Add push notifications": sample("Show platform changes", "乗り場の変更を表示")
        case "Fix memory leak in image cache": sample("Keep only the latest rail map", "最新の路線図だけを保存")
        case "Initial commit": sample("Add the school line", "学園線を追加")
        case "Add constellation search": sample("Find constellations by name", "星座の名前で検索")
        case "Improve star map rendering": sample("Sharpen the night sky map", "夜空の地図を見やすく調整")
        case "Add widget support": sample("Show the next club meeting", "次の部活予定を表示")
        default: sample("Update the club schedule", "部活の予定を更新")
        }
        let author = sample("Himari", "ヒマリ")
        let sha = String((id.utf8.map { String(format: "%02x", $0) }.joined() + String(repeating: "0", count: 40)).prefix(40))
        #else
        let subject = message
        let author = "Demo User"
        let sha = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(40))
        #endif
        return CiBuildRun(
            id: "demo-build-\(id)",
            attributes: .init(
                number: number,
                createdDate: date,
                startedDate: progress == .pending ? nil : date,
                finishedDate: progress == .complete ? date : nil,
                sourceCommit: .init(
                    commitSha: sha,
                    message: subject,
                    author: .init(displayName: author)
                ),
                executionProgress: progress,
                completionStatus: status
            ),
            relationships: nil
        )
    }
}
