import Foundation
import Observation

@Observable
final class LatestBuildCache {
    static let shared = LatestBuildCache()

    private var entries: [String: CiBuildRun] = [:]
    private var isLoaded = false
    private let plistURL: URL
    private let legacyJSONURL: URL

    private init() {
        plistURL = CacheStorage.cachesDirectory.appendingPathComponent("LatestBuildCache.plist")
        legacyJSONURL = CacheStorage.cachesDirectory.appendingPathComponent("LatestBuildCache.json")
    }

    /// Loads cached entries off the main thread at app launch so the first view render hits memory.
    func preload() {
        guard !isLoaded else { return }
        let plistURL = self.plistURL
        let legacyJSONURL = self.legacyJSONURL
        Task.detached(priority: .userInitiated) {
            let loaded = CacheStorage.load([String: CiBuildRun].self, plistURL: plistURL, legacyJSONURL: legacyJSONURL)
            await MainActor.run {
                guard !self.isLoaded else { return }
                if let loaded {
                    self.entries = loaded.value
                }
                self.isLoaded = true
                if loaded?.migrated == true {
                    self.saveToDisk()
                }
            }
        }
    }

    func load(forAppIDs appIDs: [String]) -> [String: CiBuildRun] {
        ensureLoaded()
        let idSet = Set(appIDs)
        var result: [String: CiBuildRun] = [:]
        result.reserveCapacity(min(entries.count, idSet.count))
        for (appID, build) in entries where idSet.contains(appID) {
            result[appID] = build
        }
        return result
    }

    func save(_ builds: [String: CiBuildRun], forAppIDs appIDs: [String]) {
        ensureLoaded()
        // Replace entries for every app that was checked so apps whose builds are
        // gone don't keep a stale status.
        for appID in appIDs {
            entries[appID] = builds[appID]
        }
        saveToDisk()
    }

    func remove(forAppIDs appIDs: [String]) {
        guard !appIDs.isEmpty else { return }
        ensureLoaded()
        for appID in appIDs {
            entries.removeValue(forKey: appID)
        }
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
        if let loaded = CacheStorage.load([String: CiBuildRun].self, plistURL: plistURL, legacyJSONURL: legacyJSONURL) {
            entries = loaded.value
            isLoaded = true
            if loaded.migrated {
                saveToDisk()
            }
        } else {
            isLoaded = true
        }
    }

    private func saveToDisk() {
        let snapshot = entries
        CacheStorage.saveAsync(snapshot, to: plistURL, removingLegacyURL: legacyJSONURL)
    }
}
