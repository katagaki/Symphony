import Foundation

nonisolated struct CiWorkflow: Codable, Identifiable, Sendable, Hashable {
    let id: String
    var attributes: Attributes
    var relationships: Relationships?

    nonisolated struct Attributes: Codable, Sendable, Hashable {
        var name: String
        var description: String?
        var lastModifiedDate: String?
        var isEnabled: Bool?
        var isLockedForEditing: Bool?
        var clean: Bool?
        var containerFilePath: String?
        var actions: [CiAction]?
        var branchStartCondition: CiBranchStartCondition?
        var tagStartCondition: CiTagStartCondition?
        var pullRequestStartCondition: CiPullRequestStartCondition?
        var scheduledStartCondition: CiScheduledStartCondition?

        init(
            name: String,
            description: String? = nil,
            lastModifiedDate: String? = nil,
            isEnabled: Bool? = nil,
            isLockedForEditing: Bool? = nil,
            clean: Bool? = nil,
            containerFilePath: String? = nil,
            actions: [CiAction]? = nil,
            branchStartCondition: CiBranchStartCondition? = nil,
            tagStartCondition: CiTagStartCondition? = nil,
            pullRequestStartCondition: CiPullRequestStartCondition? = nil,
            scheduledStartCondition: CiScheduledStartCondition? = nil
        ) {
            self.name = name
            self.description = description
            self.lastModifiedDate = lastModifiedDate
            self.isEnabled = isEnabled
            self.isLockedForEditing = isLockedForEditing
            self.clean = clean
            self.containerFilePath = containerFilePath
            self.actions = actions
            self.branchStartCondition = branchStartCondition
            self.tagStartCondition = tagStartCondition
            self.pullRequestStartCondition = pullRequestStartCondition
            self.scheduledStartCondition = scheduledStartCondition
        }
    }

    nonisolated struct Relationships: Codable, Sendable, Hashable {
        var repository: ResourceRelationship?
        var xcodeVersion: ResourceRelationship?
        var macOsVersion: ResourceRelationship?
        var product: ResourceRelationship?

        nonisolated struct ResourceRelationship: Codable, Sendable, Hashable {
            let data: APIResourceIdentifier?
        }

        init(
            repository: ResourceRelationship? = nil,
            xcodeVersion: ResourceRelationship? = nil,
            macOsVersion: ResourceRelationship? = nil,
            product: ResourceRelationship? = nil
        ) {
            self.repository = repository
            self.xcodeVersion = xcodeVersion
            self.macOsVersion = macOsVersion
            self.product = product
        }
    }
}

/// Full workflow response paired with resolved included environment and repository resources.
nonisolated struct CiWorkflowDetail: Sendable {
    var workflow: CiWorkflow
    var xcodeVersion: CiXcodeVersion?
    var macOsVersion: CiMacOsVersion?
    var repository: ScmRepository?
}

// MARK: - Workflow Actions

nonisolated struct CiAction: Codable, Sendable, Hashable, Identifiable {
    var name: String?
    var actionType: ActionType?
    var destination: Destination?
    var buildDistributionAudience: BuildDistributionAudience?
    var scheme: String?
    var platform: Platform?
    var isRequiredToPass: Bool?
    var testConfiguration: TestConfiguration?

    var id: String {
        "\(name ?? "")|\(actionType?.rawValue ?? "")|\(platform?.rawValue ?? "")|\(scheme ?? "")"
    }

    nonisolated struct TestConfiguration: Codable, Sendable, Hashable {
        var kind: String?
        var testPlanName: String?
        var testDestinations: [TestDestination]?

        nonisolated struct TestDestination: Codable, Sendable, Hashable {
            var deviceTypeName: String?
            var deviceTypeIdentifier: String?
            var runtimeName: String?
            var runtimeIdentifier: String?
            var kind: String?
        }
    }

    nonisolated enum ActionType: String, Codable, Sendable, Hashable, CaseIterable {
        case build = "BUILD"
        case analyze = "ANALYZE"
        case test = "TEST"
        case archive = "ARCHIVE"

        var displayName: String {
            switch self {
            case .build: String(localized: "Workflow.ActionType.Build")
            case .analyze: String(localized: "Workflow.ActionType.Analyze")
            case .test: String(localized: "Workflow.ActionType.Test")
            case .archive: String(localized: "Workflow.ActionType.Archive")
            }
        }
    }

    nonisolated enum Platform: String, Codable, Sendable, Hashable, CaseIterable {
        case ios = "IOS"
        case macos = "MACOS"
        case tvos = "TVOS"
        case watchos = "WATCHOS"
        case visionos = "VISIONOS"

        var displayName: String {
            switch self {
            case .ios: "iOS"
            case .macos: "macOS"
            case .tvos: "tvOS"
            case .watchos: "watchOS"
            case .visionos: "visionOS"
            }
        }

        var defaultDestination: Destination {
            switch self {
            case .ios: .anyIosSimulator
            case .macos: .anyMac
            case .tvos: .anyTvosSimulator
            case .watchos: .anyWatchosSimulator
            case .visionos: .anyVisionosSimulator
            }
        }

        var validDestinations: [Destination] {
            switch self {
            case .ios: [.anyIosSimulator, .anyIosDevice]
            case .macos: [.anyMac, .anyMacCatalyst]
            case .tvos: [.anyTvosSimulator, .anyTvosDevice]
            case .watchos: [.anyWatchosSimulator, .anyWatchosDevice]
            case .visionos: [.anyVisionosSimulator, .anyVisionosDevice]
            }
        }
    }

    nonisolated enum Destination: String, Codable, Sendable, Hashable, CaseIterable {
        case anyIosDevice = "ANY_IOS_DEVICE"
        case anyIosSimulator = "ANY_IOS_SIMULATOR"
        case anyTvosDevice = "ANY_TVOS_DEVICE"
        case anyTvosSimulator = "ANY_TVOS_SIMULATOR"
        case anyWatchosDevice = "ANY_WATCHOS_DEVICE"
        case anyWatchosSimulator = "ANY_WATCHOS_SIMULATOR"
        case anyMac = "ANY_MAC"
        case anyMacCatalyst = "ANY_MAC_CATALYST"
        case anyVisionosDevice = "ANY_VISIONOS_DEVICE"
        case anyVisionosSimulator = "ANY_VISIONOS_SIMULATOR"

        var displayName: String {
            switch self {
            case .anyIosDevice: String(localized: "Workflow.Destination.AnyIosDevice")
            case .anyIosSimulator: String(localized: "Workflow.Destination.AnyIosSimulator")
            case .anyTvosDevice: String(localized: "Workflow.Destination.AnyTvosDevice")
            case .anyTvosSimulator: String(localized: "Workflow.Destination.AnyTvosSimulator")
            case .anyWatchosDevice: String(localized: "Workflow.Destination.AnyWatchosDevice")
            case .anyWatchosSimulator: String(localized: "Workflow.Destination.AnyWatchosSimulator")
            case .anyMac: String(localized: "Workflow.Destination.AnyMac")
            case .anyMacCatalyst: String(localized: "Workflow.Destination.AnyMacCatalyst")
            case .anyVisionosDevice: String(localized: "Workflow.Destination.AnyVisionosDevice")
            case .anyVisionosSimulator: String(localized: "Workflow.Destination.AnyVisionosSimulator")
            }
        }
    }

    nonisolated enum BuildDistributionAudience: String, Codable, Sendable, Hashable, CaseIterable {
        case internalOnly = "INTERNAL_ONLY"
        case appStoreEligible = "APP_STORE_ELIGIBLE"

        var displayName: String {
            switch self {
            case .internalOnly: String(localized: "Workflow.Distribution.InternalOnly")
            case .appStoreEligible: String(localized: "Workflow.Distribution.AppStoreEligible")
            }
        }
    }
}

// MARK: - Workflow Start Conditions

nonisolated struct CiGitPatternMatcher: Codable, Sendable, Hashable {
    var isAllMatch: Bool?
    var patterns: [Pattern]?

    nonisolated struct Pattern: Codable, Sendable, Hashable {
        var pattern: String?
        var isPrefix: Bool?
    }

    static var allText: String { String(localized: "Workflow.Pattern.All") }
    static var anyText: String { String(localized: "Workflow.Pattern.Any") }

    var summaryText: String {
        if isAllMatch == true {
            return Self.allText
        }
        let items = (patterns ?? []).compactMap { item -> String? in
            guard let text = item.pattern, !text.isEmpty else { return nil }
            return item.isPrefix == true ? "\(text)*" : text
        }
        return items.isEmpty ? Self.anyText : items.joined(separator: ", ")
    }
}

nonisolated struct CiFilesAndFoldersRule: Codable, Sendable, Hashable {
    var mode: String?
    var matchers: [Matcher]?

    static let anyFile = CiFilesAndFoldersRule(mode: "START_IF_ANY_FILE_MATCHES", matchers: [])

    nonisolated struct Matcher: Codable, Sendable, Hashable {
        var directory: String?
        var fileExtension: String?
        var fileName: String?
    }
}

nonisolated struct CiBranchStartCondition: Codable, Sendable, Hashable {
    var source: CiGitPatternMatcher?
    var filesAndFoldersRule: CiFilesAndFoldersRule?
    var autoCancel: Bool?
}

nonisolated struct CiTagStartCondition: Codable, Sendable, Hashable {
    var source: CiGitPatternMatcher?
    var filesAndFoldersRule: CiFilesAndFoldersRule?
    var autoCancel: Bool?
}

nonisolated struct CiPullRequestStartCondition: Codable, Sendable, Hashable {
    var source: CiGitPatternMatcher?
    var destination: CiGitPatternMatcher?
    var filesAndFoldersRule: CiFilesAndFoldersRule?
    var autoCancel: Bool?
}

nonisolated struct CiScheduledStartCondition: Codable, Sendable, Hashable {
    var source: CiGitPatternMatcher?
    var schedule: Schedule?

    nonisolated struct Schedule: Codable, Sendable, Hashable {
        var frequency: Frequency?
        var days: [Day]?
        var hour: Int?
        var minute: Int?
        var timezone: String?

        nonisolated enum Frequency: String, Codable, Sendable, Hashable, CaseIterable {
            case hourly = "HOURLY"
            case daily = "DAILY"
            case weekly = "WEEKLY"

            var displayName: String {
                switch self {
                case .hourly: String(localized: "Workflow.Frequency.Hourly")
                case .daily: String(localized: "Workflow.Frequency.Daily")
                case .weekly: String(localized: "Workflow.Frequency.Weekly")
                }
            }
        }

        nonisolated enum Day: String, Codable, Sendable, Hashable, CaseIterable {
            case sunday = "SUNDAY"
            case monday = "MONDAY"
            case tuesday = "TUESDAY"
            case wednesday = "WEDNESDAY"
            case thursday = "THURSDAY"
            case friday = "FRIDAY"
            case saturday = "SATURDAY"

            var shortName: String {
                let symbols = Calendar.current.shortWeekdaySymbols
                let index = Self.allCases.firstIndex(of: self) ?? 0
                return symbols.indices.contains(index) ? symbols[index] : rawValue.capitalized
            }
        }
    }
}
