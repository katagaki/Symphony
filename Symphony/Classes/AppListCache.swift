import Foundation
import Observation

nonisolated struct CachedAppList: Codable, Sendable {
    var apps: [CiApp]
    var fetchedAt: Date
}

@Observable
final class AppListCache {
    static let shared = AppListCache()

    private var entries: [String: CachedAppList] = [:]
    private var isLoaded = false
    private let plistURL: URL
    private let legacyJSONURL: URL

    private init() {
        plistURL = CacheStorage.cachesDirectory.appendingPathComponent("AppListCache.plist")
        legacyJSONURL = CacheStorage.cachesDirectory.appendingPathComponent("AppListCache.json")
    }

    /// Loads cached entries off the main thread at app launch so the first view render hits memory.
    func preload() {
        guard !isLoaded else { return }
        let plistURL = self.plistURL
        let legacyJSONURL = self.legacyJSONURL
        Task.detached(priority: .userInitiated) {
            let result = Self.readFromDisk(plistURL: plistURL, legacyJSONURL: legacyJSONURL)
            await MainActor.run {
                guard !self.isLoaded else { return }
                self.entries = result.entries
                self.isLoaded = true
                if result.migrated {
                    self.saveToDisk()
                }
            }
        }
    }

    func load(forAccountID accountID: String) -> CachedAppList? {
        ensureLoaded()
        return entries[accountID]
    }

    func save(_ apps: [CiApp], forAccountID accountID: String) {
        ensureLoaded()
        entries[accountID] = CachedAppList(apps: apps, fetchedAt: .now)
        saveToDisk()
    }

    func remove(forAccountID accountID: String) {
        ensureLoaded()
        entries.removeValue(forKey: accountID)
        saveToDisk()
    }

    func clearAll() {
        isLoaded = true
        entries.removeAll()
        saveToDisk()
    }

    // MARK: - Persistence

    private func ensureLoaded() {
        guard !isLoaded else { return }
        let result = Self.readFromDisk(plistURL: plistURL, legacyJSONURL: legacyJSONURL)
        entries = result.entries
        isLoaded = true
        if result.migrated {
            saveToDisk()
        }
    }

    private nonisolated static func readFromDisk(
        plistURL: URL,
        legacyJSONURL: URL
    ) -> (entries: [String: CachedAppList], migrated: Bool) {
        if let loaded = CacheStorage.load([String: CachedAppList].self, plistURL: plistURL, legacyJSONURL: legacyJSONURL) {
            return (loaded.value, loaded.migrated)
        }
        if let legacy = CacheStorage.decodeJSON([String: [CiApp]].self, from: legacyJSONURL) {
            // Migrate the pre-timestamp format; the file's modification date is the
            // closest approximation of when the data was fetched.
            let modified = (try? FileManager.default.attributesOfItem(atPath: legacyJSONURL.path))?[.modificationDate] as? Date
            let migrated = legacy.mapValues { CachedAppList(apps: $0, fetchedAt: modified ?? .distantPast) }
            return (migrated, true)
        }
        return ([:], false)
    }

    private func saveToDisk() {
        let snapshot = entries
        CacheStorage.saveAsync(snapshot, to: plistURL, removingLegacyURL: legacyJSONURL)
    }
}
