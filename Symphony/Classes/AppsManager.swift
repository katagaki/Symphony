import AppIntents
import Foundation
import Observation

@Observable
final class AppsManager {
    var apps: [CiApp] = []
    /// Latest build run per app ID, for apps that have at least one build.
    var latestBuildByApp: [String: CiBuildRun] = [:]
    var isLoading: Bool = false
    var isRefreshing: Bool = false
    var error: String?
    /// When the data currently on screen was fetched from the network.
    var lastUpdated: Date?
    /// True when the last refresh failed and the view is showing cached data.
    var isShowingStaleData: Bool = false

    private let api: AppStoreConnectAPI?
    private let isDemoMode: Bool
    private let cacheKey: String?

    init(api: AppStoreConnectAPI, accountID: String?) {
        self.api = api
        self.isDemoMode = false
        self.cacheKey = accountID
    }

    init(demoMode: Bool) {
        self.api = nil
        self.isDemoMode = true
        self.cacheKey = nil
    }

    func loadApps() async {
        error = nil
        if isDemoMode {
            apps = DemoData.apps
            latestBuildByApp = DemoData.apps.reduce(into: [:]) { result, app in
                result[app.id] = DemoData.latestBuildRun(forAppID: app.id)
            }
            return
        }
        guard let api else { return }

        // Show cached data immediately so the view renders without waiting on the network.
        let hadCache = applyCache()
        isLoading = !hadCache
        isRefreshing = hadCache

        // Fetch the app list and the CI products map concurrently so latest-build lookups
        // don't pay an extra sequential round-trip per app.
        async let fetchedApps = api.listApps()
        async let fetchedProducts: [String: String]? = try? await api.listCiProductsByAppID()

        do {
            apps = try await fetchedApps
            lastUpdated = .now
            isShowingStaleData = false
            saveCache()
            // Let Siri and Spotlight offer phrases for the newly loaded apps.
            ConductorShortcuts.updateAppShortcutParameters()
        } catch {
            // Keep showing cached data on failure, but let the view flag it as stale;
            // only surface the error if we have nothing.
            if apps.isEmpty {
                self.error = error.localizedDescription
            } else {
                isShowingStaleData = true
            }
        }
        isLoading = false
        isRefreshing = false

        let productsByApp = await fetchedProducts
        await loadLatestBuilds(productsByApp: productsByApp)
    }

    /// Fetches the latest build run for every app, a few apps at a time to stay
    /// within API rate limits. Apps whose fetch fails keep their cached status.
    func loadLatestBuilds(productsByApp: [String: String]? = nil) async {
        guard let api, !apps.isEmpty else { return }
        let appIDs = apps.map(\.id)
        let appIDSet = Set(appIDs)
        let appsByID = Dictionary(apps.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var latest = latestBuildByApp
        var checkedAppIDs: [String] = []

        // Resolve product IDs in a single call if the caller didn't already fetch them.
        let resolvedProducts: [String: String]?
        if let productsByApp {
            resolvedProducts = productsByApp
        } else {
            resolvedProducts = try? await api.listCiProductsByAppID()
        }

        // Only query apps that have an Xcode Cloud product when the batch map succeeded;
        // apps absent from the map have no product and need zero network requests.
        let appIDsToFetch: [String]
        if let resolvedProducts {
            var toFetch: [String] = []
            toFetch.reserveCapacity(resolvedProducts.count)
            for appID in appIDs {
                if resolvedProducts[appID] != nil {
                    toFetch.append(appID)
                } else {
                    latest[appID] = nil
                    checkedAppIDs.append(appID)
                }
            }
            appIDsToFetch = toFetch
        } else {
            appIDsToFetch = appIDs
        }

        var pending = appIDsToFetch[...]
        let maxConcurrent = 6

        // Workers on the main actor take apps off the shared queue until it's empty, rather
        // than a task group: the 1.4 crash aborted in a group child completing as statuses loaded.
        let workers = (0..<min(maxConcurrent, appIDsToFetch.count)).map { _ in
            Task {
                while !Task.isCancelled, let appID = pending.popFirst() {
                    do {
                        let run: CiBuildRun?
                        if let productID = resolvedProducts?[appID] {
                            run = try await api.latestBuildRun(forProductID: productID)
                        } else {
                            run = try await api.latestBuildRun(forAppID: appID)
                        }
                        latest[appID] = run
                        checkedAppIDs.append(appID)
                        if let run, let app = appsByID[appID] {
                            AppIconCache.shared.noteBuildRuns([run], for: app, api: api)
                        }
                    } catch APIError.notFound {
                        // No Xcode Cloud product for this app.
                        latest[appID] = nil
                        checkedAppIDs.append(appID)
                    } catch {
                        continue
                    }
                    latestBuildByApp = latest
                }
            }
        }
        await withTaskCancellationHandler {
            for worker in workers {
                await worker.value
            }
        } onCancel: {
            for worker in workers {
                worker.cancel()
            }
        }

        latestBuildByApp = latest.filter { appIDSet.contains($0.key) }
        LatestBuildCache.shared.save(latestBuildByApp, forAppIDs: checkedAppIDs)
    }

    // MARK: - Cache

    @discardableResult
    private func applyCache() -> Bool {
        guard apps.isEmpty,
              let cacheKey,
              let cached = AppListCache.shared.load(forAccountID: cacheKey),
              !cached.apps.isEmpty else {
            return !apps.isEmpty
        }
        apps = cached.apps
        lastUpdated = cached.fetchedAt
        latestBuildByApp = LatestBuildCache.shared.load(forAppIDs: cached.apps.map(\.id))
        return true
    }

    private func saveCache() {
        guard let cacheKey, !apps.isEmpty else { return }
        AppListCache.shared.save(apps, forAccountID: cacheKey)
    }
}
