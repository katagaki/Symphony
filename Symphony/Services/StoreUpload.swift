import CryptoKit
import Foundation

nonisolated private struct UploadRequest<Attributes: Encodable & Sendable>: Encodable, Sendable {
    let data: Resource
    struct Resource: Encodable {
        let type: String
        var id: String? = nil
        let attributes: Attributes
        var relationships: [String: APIRelationship]? = nil
    }
}

nonisolated private struct FileMetadata: Encodable, Sendable {
    let assetType = "ASSET"
    let fileName: String
    let fileSize: Int
    let uti: String
}

nonisolated private struct FileCommit: Encodable, Sendable {
    let uploaded = true
    let sourceFileChecksums: [String: [String: String]]
}

nonisolated private struct ReservedFile: Decodable, Sendable {
    let id: String
    let attributes: Attributes
    struct Attributes: Decodable {
        let uploadOperations: [Part]
    }
    struct Part: Decodable {
        let url: URL
        let method: String
        let offset: Int
        let length: Int
        let requestHeaders: [Header]?
    }
    struct Header: Decodable {
        let name: String
        let value: String
    }
}

extension AppStoreConnectAPI {
    func uploadBuild(appID: String, file: URL, platform: String, version: String, number: String,
                     progress: @Sendable @MainActor (Double) -> Void) async throws {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let upload = UploadRequest<[String: String]>(data: .init(type: "buildUploads", attributes: [
            "platform": platform, "cfBundleShortVersionString": version, "cfBundleVersion": number
        ], relationships: ["app": .init(data: .init(type: "apps", id: appID))]))
        let result: APIResponse<APIResourceIdentifier> = try await client.post(path: "/v1/buildUploads", body: upload)
        let metadata = FileMetadata(fileName: file.lastPathComponent, fileSize: size,
                                    uti: platform == "MAC_OS" ? "com.apple.pkg" : "com.apple.ipa")
        let reservation = UploadRequest<FileMetadata>(data: .init(type: "buildUploadFiles", attributes: metadata,
            relationships: ["buildUpload": .init(data: result.data)]))
        let response: APIResponse<ReservedFile> = try await client.post(path: "/v1/buildUploadFiles", body: reservation)
        var digest = SHA256()
        var offset = 0
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        for part in response.data.attributes.uploadOperations.sorted(by: { $0.offset < $1.offset }) {
            guard part.offset == offset, part.length > 0, part.length <= size - offset,
                  part.url.scheme == "https", part.method == "PUT" else { throw APIError.invalidResponse }
            let temporary = URL.temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try Data().write(to: temporary)
            let output = try FileHandle(forWritingTo: temporary)
            defer { try? output.close() }
            var remaining = part.length
            while remaining > 0 {
                try Task.checkCancellation()
                guard let data = try input.read(upToCount: min(remaining, 1_048_576)), !data.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                try output.write(contentsOf: data)
                digest.update(data: data)
                remaining -= data.count
            }
            var request = URLRequest(url: part.url, timeoutInterval: 600)
            request.httpMethod = part.method
            for header in part.requestHeaders ?? [] { request.setValue(header.value, forHTTPHeaderField: header.name) }
            let (_, status) = try await session.upload(for: request, fromFile: temporary)
            guard let http = status as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            offset += part.length
            await progress(Double(offset) / Double(size))
        }
        guard offset == size else { throw APIError.invalidResponse }
        let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
        let commit = FileCommit(sourceFileChecksums: ["file": ["algorithm": "SHA_256", "hash": hash]])
        let body = UploadRequest<FileCommit>(data: .init(type: "buildUploadFiles", id: response.data.id, attributes: commit))
        let _: APIResponse<APIResourceIdentifier> = try await client.patch(path: "/v1/buildUploadFiles/\(response.data.id)", body: body)
    }
}
