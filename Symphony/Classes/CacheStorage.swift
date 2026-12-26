import Foundation

/// Binary plist caches, written on a serial background queue.
nonisolated enum CacheStorage {
    static let ioQueue = DispatchQueue(label: "com.symphony.cache-io", qos: .utility)

    static let cachesDirectory: URL = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)
        .first!

    static func decodeBinaryPlist<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return try? PropertyListDecoder().decode(type, from: data)
    }

    static func decodeJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    /// Loads a cached value from its binary plist file, falling back to a legacy JSON
    /// file if one exists. When `migrated` is true, the caller should persist the binary
    /// plist and remove the legacy file.
    static func load<T: Decodable>(
        _ type: T.Type,
        plistURL: URL,
        legacyJSONURL: URL? = nil
    ) -> (value: T, migrated: Bool)? {
        if let decoded = decodeBinaryPlist(type, from: plistURL) {
            return (decoded, false)
        }
        if let legacyJSONURL, let decoded = decodeJSON(type, from: legacyJSONURL) {
            return (decoded, true)
        }
        return nil
    }

    /// Encodes `value` as a binary property list and writes it atomically off the main thread.
    static func saveAsync<T: Encodable & Sendable>(
        _ value: T,
        to url: URL,
        removingLegacyURL legacyURL: URL? = nil
    ) {
        ioQueue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(value) else { return }
            let directory = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try? data.write(to: url, options: .atomic)
            if let legacyURL, FileManager.default.fileExists(atPath: legacyURL.path) {
                try? FileManager.default.removeItem(at: legacyURL)
            }
        }
    }

    static func removeAsync(at url: URL) {
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
