import Foundation
import Observation

nonisolated struct CachedAppWorkflows: Codable, Sendable {
    var productID: String?
    var workflows: [CiWorkflow]
    var buildRunsByWorkflow: [String: [CiBuildRun]]
    var branchNamesByBuildRun: [String: String]
    // Optional so entries written before timestamps were introduced still decode.
    var fetchedAt: Date?
}

@Observable
final class WorkflowCache {
    static let shared = WorkflowCache()

    private var entries: [String: CachedAppWorkflows] = [:]
    private var loadedAppIDs: Set<String> = []
    private var didLoadAllShards = false
    private var didCheckLegacyMigration = false
    private let shardsDirectory: URL
    private let legacyJSONURL: URL

    private init() {
        shardsDirectory = CacheStorage.cachesDirectory.appendingPathComponent("WorkflowCache", isDirectory: true)
        legacyJSONURL = CacheStorage.cachesDirectory.appendingPathComponent("WorkflowCache.json")
    }

    /// Loads only the requested app's shard from disk, avoiding decoding other apps' build histories.
    func load(forAppID appID: String) -> CachedAppWorkflows? {
        migrateLegacyIfNeeded()
        if loadedAppIDs.contains(appID) {
            return entries[appID]
        }
        loadedAppIDs.insert(appID)
        if let decoded = CacheStorage.decodeBinaryPlist(CachedAppWorkflows.self, from: shardURL(for: appID)) {
            entries[appID] = decoded
            return decoded
        }
        return nil
    }

    /// Every cached workflow, paired with the ID of the app it belongs to.
    func allWorkflows() -> [(appID: String, workflow: CiWorkflow)] {
        loadAllShardsIfNeeded()
        return entries.flatMap { appID, cached in
            cached.workflows.map { (appID, $0) }
        }
    }

    func save(_ cached: CachedAppWorkflows, forAppID appID: String) {
        migrateLegacyIfNeeded()
        entries[appID] = cached
        loadedAppIDs.insert(appID)
        CacheStorage.saveAsync(cached, to: shardURL(for: appID))
    }

    func remove(forAppIDs appIDs: [String]) {
        guard !appIDs.isEmpty else { return }
        migrateLegacyIfNeeded()
        for appID in appIDs {
            entries.removeValue(forKey: appID)
            loadedAppIDs.insert(appID)
            CacheStorage.removeFileAsync(at: shardURL(for: appID))
        }
    }

    func clearAll() {
        didCheckLegacyMigration = true
        didLoadAllShards = true
        entries.removeAll()
        loadedAppIDs.removeAll()
        CacheStorage.removeDirectoryAsync(at: shardsDirectory)
        CacheStorage.removeFileAsync(at: legacyJSONURL)
    }

    // MARK: - Persistence

    private func shardURL(for appID: String) -> URL {
        // App Store Connect IDs are alphanumeric, but sanitize defensively.
        let safeID = appID.replacingOccurrences(of: "/", with: "_")
        return shardsDirectory.appendingPathComponent("\(safeID).plist")
    }

    private func migrateLegacyIfNeeded() {
        guard !didCheckLegacyMigration else { return }
        didCheckLegacyMigration = true
        guard FileManager.default.fileExists(atPath: legacyJSONURL.path),
              let legacy = CacheStorage.decodeJSON([String: CachedAppWorkflows].self, from: legacyJSONURL) else {
            return
        }
        for (appID, cached) in legacy {
            entries[appID] = cached
            loadedAppIDs.insert(appID)
            CacheStorage.saveAsync(cached, to: shardURL(for: appID))
        }
        CacheStorage.removeFileAsync(at: legacyJSONURL)
    }

    private func loadAllShardsIfNeeded() {
        migrateLegacyIfNeeded()
        guard !didLoadAllShards else { return }
        didLoadAllShards = true
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: shardsDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for fileURL in files where fileURL.pathExtension == "plist" {
            let appID = fileURL.deletingPathExtension().lastPathComponent
            if loadedAppIDs.contains(appID) { continue }
            loadedAppIDs.insert(appID)
            if let decoded = CacheStorage.decodeBinaryPlist(CachedAppWorkflows.self, from: fileURL) {
                entries[appID] = decoded
            }
        }
    }
}
