import Foundation
import SwiftUI
import UIKit

/// Caches app icon URLs and decoded icon images. Icons come from the app's latest uploaded build,
/// preferring iOS builds for multiplatform apps, falling back to the iTunes lookup API for apps
/// that have never had a build icon. Build lookups count toward the App Store Connect hourly quota,
/// so they are rate limited and skipped entirely when the quota runs low.
@Observable
final class AppIconCache {
    static let shared = AppIconCache()

    private nonisolated enum Source: String, Codable, Sendable {
        case build
        case iTunes
    }

    private nonisolated struct CacheEntry: Codable, Sendable {
        /// nil when no icon was found, so the lookup isn't repeated on every appearance.
        var urlString: String?
        var fetchedAt: Date
        /// nil for entries cached before build icons were supported, which came from iTunes.
        var source: Source?
        /// When the app's uploaded builds were last queried successfully.
        var buildsCheckedAt: Date?
        /// Finish date of the newest successful build run whose builds have been checked.
        var handledRunFinishedAt: Date?
        /// Whether a build icon came from an iOS build; nil for build icons cached before
        /// platforms were tracked, which are rechecked so an iOS icon can replace them.
        var iconIsIOS: Bool?
    }

    private var entries: [String: CacheEntry] = [:]
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var inFlight: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var inFlightImages: [URL: Task<UIImage?, Never>] = [:]
    @ObservationIgnored private var lastBuildAttempt: [String: Date] = [:]
    @ObservationIgnored private var pendingSaveTask: Task<Void, Never>?
    @ObservationIgnored private let plistURL: URL
    @ObservationIgnored private let legacyJSONURL: URL
    @ObservationIgnored private let imageCache: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.countLimit = 200
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    @ObservationIgnored private let imageSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpMaximumConnectionsPerHost = 12
        configuration.requestCachePolicy = .returnCacheDataElseLoad
        configuration.urlCache = URLCache(
            memoryCapacity: 16 * 1024 * 1024,
            diskCapacity: 64 * 1024 * 1024
        )
        return URLSession(configuration: configuration)
    }()

    private let iconSize = 512
    private let iTunesTTL: TimeInterval = 24 * 3600
    // Apps without a build icon yet are rechecked daily in case they gain one.
    private let buildRecheckInterval: TimeInterval = 24 * 3600
    // New icons normally arrive via noteBuildRuns; this catches successful runs it never saw.
    private let buildIconTTL: TimeInterval = 7 * 24 * 3600
    private let forcedBuildRecheckInterval: TimeInterval = 15 * 60
    private let buildRetryInterval: TimeInterval = 5 * 60
    // How long after a run finishes its build may still be processing without an icon.
    private let processingGracePeriod: TimeInterval = 2 * 3600
    private let maxAge: TimeInterval = 7 * 24 * 3600 // Drop iTunes entries untouched for a week.

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private init() {
        plistURL = CacheStorage.cachesDirectory.appendingPathComponent("AppIconCache.plist")
        legacyJSONURL = CacheStorage.cachesDirectory.appendingPathComponent("AppIconCache.json")
    }

    /// Loads cached icon metadata off the main thread at app launch.
    func preload() {
        guard !isLoaded else { return }
        let plistURL = self.plistURL
        let legacyJSONURL = self.legacyJSONURL
        Task.detached(priority: .userInitiated) {
            let loaded = CacheStorage.load([String: CacheEntry].self, plistURL: plistURL, legacyJSONURL: legacyJSONURL)
            await MainActor.run {
                guard !self.isLoaded else { return }
                if let loaded {
                    self.entries = loaded.value
                }
                self.isLoaded = true
                let pruned = self.pruneExpired()
                if loaded?.migrated == true || pruned {
                    self.scheduleSave()
                }
            }
        }
    }

    /// The cached icon URL. Views reading this re-render when the icon changes.
    func cachedIconURL(forBundleID bundleId: String) -> URL? {
        ensureLoaded()
        return entries[bundleId]?.urlString.flatMap(URL.init(string:))
    }

    /// Synchronously returns an already-decoded icon image from the in-memory cache.
    func cachedImage(for url: URL) -> UIImage? {
        imageCache.object(forKey: url as NSURL)
    }

    /// Loads, decodes off-main-actor, and caches the icon image for a URL.
    func loadImage(for url: URL) async -> UIImage? {
        if let cached = imageCache.object(forKey: url as NSURL) {
            return cached
        }
        if let existing = inFlightImages[url] {
            return await existing.value
        }
        let session = self.imageSession
        let task = Task<UIImage?, Never> {
            let image: UIImage? = await Task.detached(priority: .userInitiated) {
                guard let (data, response) = try? await session.data(from: url) else { return nil }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    return nil
                }
                guard let decoded = UIImage(data: data) else { return nil }
                return decoded.preparingForDisplay() ?? decoded
            }.value
            if let image {
                let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
                self.imageCache.setObject(image, forKey: url as NSURL, cost: cost)
            }
            return image
        }
        inFlightImages[url] = task
        let result = await task.value
        if inFlightImages[url] == task {
            inFlightImages[url] = nil
        }
        return result
    }

    /// Refreshes the app's icon if the cached one is missing or due for a recheck.
    func loadIcon(for app: CiApp, api: AppStoreConnectAPI?, forceRefresh: Bool = false) async {
        ensureLoaded()
        await deduplicated(app.attributes.bundleId) {
            await self.refresh(app: app, api: api, forceRefresh: forceRefresh)
        }
    }

    /// Checks build runs fetched elsewhere for a successful run newer than the current icon,
    /// and if there is one, fetches the icon from the builds it uploaded. Runs already
    /// handled cost no requests, so this is safe to call on every build list refresh.
    func noteBuildRuns(_ runs: [CiBuildRun], for app: CiApp, api: AppStoreConnectAPI) {
        ensureLoaded()
        let key = app.attributes.bundleId
        let succeeded = runs.compactMap { run -> (CiBuildRun, Date)? in
            guard run.attributes.completionStatus == .succeeded,
                  let finishedAt = run.attributes.finishedDate.flatMap(Self.parseDate) else { return nil }
            return (run, finishedAt)
        }
        // Apps seen for the first time get their icon from loadIcon instead.
        guard let (run, finishedAt) = succeeded.max(by: { $0.1 < $1.1 }),
              var entry = entries[key] else { return }
        if let handled = entry.handledRunFinishedAt, handled >= finishedAt { return }

        // A check of the app's builds made well after the run finished already covered it.
        if let checked = entry.buildsCheckedAt, checked > finishedAt.addingTimeInterval(processingGracePeriod) {
            entry.handledRunFinishedAt = finishedAt
            entries[key] = entry
            scheduleSave()
            return
        }
        guard inFlight[key] == nil, canAttemptBuildFetch(key) else { return }
        Task {
            await deduplicated(key) {
                await self.refreshFromRun(run, finishedAt: finishedAt, key: key, api: api)
            }
        }
    }

    func clearAll() {
        isLoaded = true
        entries.removeAll()
        imageCache.removeAllObjects()
        imageSession.configuration.urlCache?.removeAllCachedResponses()
        pendingSaveTask?.cancel()
        pendingSaveTask = nil
        saveToDiskNow()
    }

    // MARK: - Refreshing

    private func deduplicated(_ key: String, _ operation: @escaping () async -> Void) async {
        if let task = inFlight[key] {
            await task.value
            return
        }
        let task = Task { await operation() }
        inFlight[key] = task
        await task.value
        // A newer refresh may have replaced this one while it was finishing; leave that one in place.
        if inFlight[key] == task {
            inFlight[key] = nil
        }
    }

    private func refresh(app: CiApp, api: AppStoreConnectAPI?, forceRefresh: Bool) async {
        let key = app.attributes.bundleId

        if let api, needsBuildCheck(key, forceRefresh: forceRefresh),
           await api.hasBudgetForBackgroundRequests() {
            lastBuildAttempt[key] = .now
            do {
                let build = try await api.latestProcessedBuild(forAppID: app.id)
                var entry = entries[key] ?? CacheEntry(urlString: nil, fetchedAt: .distantPast)
                entry.buildsCheckedAt = .now
                if let build, let url = build.attributes.iconAssetToken?.url(size: iconSize) {
                    entry.urlString = url.absoluteString
                    entry.fetchedAt = .now
                    entry.source = .build
                    entry.iconIsIOS = build.platform == .iOS
                } else if entry.source == .build, entry.iconIsIOS == nil {
                    // Keep the legacy icon, but don't recheck it again before its TTL.
                    entry.iconIsIOS = false
                }
                entries[key] = entry
                scheduleSave()
            } catch {
                // Retry later; meanwhile serve whatever is cached.
            }
        }

        // An icon from a build is kept even once that build is too old to fetch.
        if entries[key]?.source == .build { return }

        if let entry = entries[key], !forceRefresh,
           Date().timeIntervalSince(entry.fetchedAt) < iTunesTTL {
            return
        }
        do {
            let url = try await fetchITunesIconURL(bundleId: key)
            var entry = entries[key] ?? CacheEntry(urlString: nil, fetchedAt: .now)
            // Keep serving the previous URL if the app is no longer found.
            entry.urlString = url?.absoluteString ?? entry.urlString
            entry.fetchedAt = .now
            entry.source = .iTunes
            entries[key] = entry
            scheduleSave()
        } catch {
            // The refresh failed; keep serving the stale URL rather than dropping the icon.
        }
    }

    private func refreshFromRun(_ run: CiBuildRun, finishedAt: Date, key: String, api: AppStoreConnectAPI) async {
        guard await api.hasBudgetForBackgroundRequests() else { return }
        lastBuildAttempt[key] = .now
        guard let builds = try? await api.listBuilds(forBuildRunID: run.id),
              var entry = entries[key] else { return }

        let icons = builds.compactMap { build -> (url: URL, isIOS: Bool)? in
            build.attributes.iconAssetToken?.url(size: self.iconSize).map { ($0, build.platform == .iOS) }
        }
        let withinGracePeriod = Date() <= finishedAt.addingTimeInterval(processingGracePeriod)
        let hasIOSIcon = entry.source == .build && entry.iconIsIOS == true

        if let icon = icons.first(where: \.isIOS) {
            entry.urlString = icon.url.absoluteString
            entry.fetchedAt = .now
            entry.source = .build
            entry.iconIsIOS = true
            entry.handledRunFinishedAt = finishedAt
        } else if withinGracePeriod, builds.contains(where: { $0.platform == .iOS }) {
            // The run's iOS build is still processing; wait for its icon rather than another platform's.
            return
        } else if let icon = icons.first, !hasIOSIcon {
            entry.urlString = icon.url.absoluteString
            entry.fetchedAt = .now
            entry.source = .build
            entry.iconIsIOS = false
            entry.handledRunFinishedAt = finishedAt
        } else if builds.isEmpty || !icons.isEmpty || !withinGracePeriod {
            // Nothing was uploaded (e.g. a test-only workflow), only other platforms' icons arrived
            // while an iOS icon is already shown, or processing never produced an icon.
            entry.handledRunFinishedAt = finishedAt
        } else {
            // Still processing; try again the next time build runs are noted.
            return
        }
        entries[key] = entry
        scheduleSave()
    }

    private func canAttemptBuildFetch(_ key: String) -> Bool {
        guard let last = lastBuildAttempt[key] else { return true }
        return Date().timeIntervalSince(last) >= buildRetryInterval
    }

    private func needsBuildCheck(_ key: String, forceRefresh: Bool) -> Bool {
        guard canAttemptBuildFetch(key) else { return false }
        guard let entry = entries[key], let checked = entry.buildsCheckedAt else { return true }
        // Build icons cached before platforms were tracked may not be the iOS icon.
        if entry.source == .build, entry.iconIsIOS == nil { return true }
        let interval: TimeInterval
        if forceRefresh {
            interval = forcedBuildRecheckInterval
        } else if entry.source == .build {
            interval = buildIconTTL
        } else {
            interval = buildRecheckInterval
        }
        return Date().timeIntervalSince(checked) >= interval
    }

    private static func parseDate(_ string: String) -> Date? {
        isoFormatterWithFractional.date(from: string) ?? isoFormatter.date(from: string)
    }

    // MARK: - Persistence

    private func ensureLoaded() {
        guard !isLoaded else { return }
        if let loaded = CacheStorage.load([String: CacheEntry].self, plistURL: plistURL, legacyJSONURL: legacyJSONURL) {
            entries = loaded.value
            isLoaded = true
            let pruned = pruneExpired()
            if loaded.migrated || pruned {
                scheduleSave()
            }
        } else {
            isLoaded = true
        }
    }

    /// Coalesces rapid bursts of icon metadata updates into a single background write.
    private func scheduleSave() {
        pendingSaveTask?.cancel()
        pendingSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.saveToDiskNow()
        }
    }

    private func saveToDiskNow() {
        let snapshot = entries
        CacheStorage.saveAsync(snapshot, to: plistURL, removingLegacyURL: legacyJSONURL)
    }

    @discardableResult
    private func pruneExpired() -> Bool {
        let now = Date()
        // Build icons are never pruned: once their build ages out they can't be fetched again.
        let pruned = entries.filter {
            $0.value.source == .build || now.timeIntervalSince($0.value.fetchedAt) < maxAge
        }
        guard pruned.count != entries.count else { return false }
        entries = pruned
        return true
    }

    // MARK: - Network

    /// Returns nil when the app isn't on the App Store; throws on network failure.
    private func fetchITunesIconURL(bundleId: String) async throws -> URL? {
        guard let lookupURL = URL(
            string: "https://itunes.apple.com/lookup?bundleId=\(bundleId)"
        ) else { return nil }

        // The session prefers cached responses of any age, which would hide a newly released app.
        let request = URLRequest(url: lookupURL, cachePolicy: .reloadIgnoringLocalCacheData)
        let (data, _) = try await imageSession.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let results = json?["results"] as? [[String: Any]]
        if let artworkString = results?.first?["artworkUrl512"] as? String {
            return URL(string: artworkString)
        }
        return nil
    }
}
