import Foundation
import Compression
import Observation

@Observable
final class BuildRunManager {
    var buildRun: CiBuildRun?
    var actions: [CiBuildAction] = []
    var artifacts: [String: [CiArtifact]] = [:]
    var logText: String?
    var gitReferences: [GitReference] = []
    var pullRequests: [ScmPullRequest] = []
    var issues: [CiIssue] = []
    var isLoading: Bool = false
    var isRefreshing: Bool = false
    var isStartingBuild: Bool = false
    var isLoadingLog: Bool = false
    var isLoadingIssues: Bool = false
    var isLoadingSources: Bool = false
    var error: String?
    var issuesError: String?

    let api: AppStoreConnectAPI?
    let isDemoMode: Bool

    init(api: AppStoreConnectAPI) {
        self.api = api
        self.isDemoMode = false
    }

    init(demoMode: Bool) {
        self.api = nil
        self.isDemoMode = true
    }

    func loadBuildRun(id: String, initial: CiBuildRun? = nil) async {
        // Seed with the build run from the list so details render without waiting on the network.
        if buildRun == nil, let initial, initial.id == id {
            buildRun = initial
        }
        isLoading = true
        error = nil
        if isDemoMode {
            actions = DemoData.buildActions(forBuildRunID: id)
        } else if let api {
            do {
                async let fetchedRun = api.getBuildRun(id: id)
                async let fetchedActions = api.listBuildActions(forBuildRunID: id)
                buildRun = try await fetchedRun
                actions = try await fetchedActions
            } catch {
                self.error = error.localizedDescription
            }
        }
        isLoading = false
    }

    /// Refetches the build run without tearing down already-rendered content.
    func refreshBuildRun(id: String) async {
        if isDemoMode { return }
        guard let api else { return }
        isRefreshing = true
        do {
            async let fetchedRun = api.getBuildRun(id: id)
            async let fetchedActions = api.listBuildActions(forBuildRunID: id)
            buildRun = try await fetchedRun
            actions = try await fetchedActions
            error = nil
        } catch {
            // Keep showing existing data; only surface the error if we have nothing.
            if actions.isEmpty {
                self.error = error.localizedDescription
            }
        }
        isRefreshing = false
    }

    /// Loads the branches, tags, and open pull requests a build can be started from.
    func loadBuildSources(workflow: CiWorkflow) async {
        if isDemoMode {
            gitReferences = DemoData.gitReferences
            pullRequests = DemoData.pullRequests
            return
        }
        guard let api else { return }
        isLoadingSources = true
        do {
            let repoID: String?
            if let existingRepoID = workflow.relationships?.repository?.data?.id {
                repoID = existingRepoID
            } else {
                repoID = try await api.getWorkflowRepositoryID(workflowID: workflow.id)
            }
            if let repoID {
                async let fetchedRefs = api.listGitReferences(forRepositoryID: repoID)
                // Pull requests are optional; a failure here shouldn't block branch selection.
                async let fetchedPRs: [ScmPullRequest] = (try? await api.listPullRequests(forRepositoryID: repoID)) ?? []
                gitReferences = try await fetchedRefs.filter { $0.attributes.isDeleted != true }
                pullRequests = (await fetchedPRs).filter { $0.attributes.isClosed != true }
            }
        } catch {
            self.error = error.localizedDescription
        }
        isLoadingSources = false
    }

    func startBuild(workflowID: String, gitReferenceID: String) async {
        if isDemoMode { return }
        guard let api else { return }
        isStartingBuild = true
        error = nil
        do {
            buildRun = try await api.startBuildRun(
                workflowID: workflowID,
                gitReferenceID: gitReferenceID
            )
        } catch {
            self.error = error.localizedDescription
        }
        isStartingBuild = false
    }

    func startBuild(workflowID: String, pullRequestID: String) async {
        if isDemoMode { return }
        guard let api else { return }
        isStartingBuild = true
        error = nil
        do {
            buildRun = try await api.startBuildRun(
                workflowID: workflowID,
                pullRequestID: pullRequestID
            )
        } catch {
            self.error = error.localizedDescription
        }
        isStartingBuild = false
    }

    func loadIssues(forActionID actionID: String) async {
        isLoadingIssues = true
        issues = []
        issuesError = nil
        if isDemoMode {
            issues = DemoData.issues(forBuildActionID: actionID)
            isLoadingIssues = false
            return
        }
        guard let api else {
            isLoadingIssues = false
            return
        }
        do {
            issues = try await api.listIssues(forBuildActionID: actionID)
        } catch {
            // A cancelled load may already have been replaced by a newer one.
            if Task.isCancelled { return }
            issuesError = error.localizedDescription
        }
        isLoadingIssues = false
    }

    func cancelBuildRun(id: String) async {
        if isDemoMode { return }
        guard let api else { return }
        do {
            try await api.cancelBuildRun(id: id)
            await loadBuildRun(id: id)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func pollBuildStatus(id: String) async {
        if isDemoMode { return }
        guard let api else { return }
        while buildRun?.attributes.executionProgress != .complete {
            try? await Task.sleep(for: .seconds(10))
            if Task.isCancelled { break }
            isRefreshing = true
            do {
                async let fetchedRun = api.getBuildRun(id: id)
                async let fetchedActions = api.listBuildActions(forBuildRunID: id)
                buildRun = try await fetchedRun
                actions = try await fetchedActions
            } catch {
                // Try again on the next pass.
            }
            isRefreshing = false
        }
    }

    func loadArtifacts(forActionID actionID: String) async {
        if isDemoMode { return }
        guard let api else { return }
        do {
            let actionArtifacts = try await api.listArtifacts(forBuildActionID: actionID)
            artifacts[actionID] = actionArtifacts
        } catch {
            self.error = error.localizedDescription
        }
    }

    func loadLog(forActionID actionID: String) async {
        isLoadingLog = true
        logText = nil
        if isDemoMode {
            logText = "Logs cannot be displayed in demo mode."
            isLoadingLog = false
            return
        }
        guard let api else {
            isLoadingLog = false
            return
        }
        do {
            let actionArtifacts: [CiArtifact]
            if let cached = artifacts[actionID] {
                actionArtifacts = cached
            } else {
                let fetched = try await api.listArtifacts(forBuildActionID: actionID)
                artifacts[actionID] = fetched
                actionArtifacts = fetched
            }

            // Prefer exact .log/.log.gz matches, then fall back to filenames containing "log"
            let logArtifact = actionArtifacts.first(where: {
                $0.attributes.fileName?.hasSuffix(".log") == true
                    || $0.attributes.fileName?.hasSuffix(".log.gz") == true
            }) ?? actionArtifacts.first(where: {
                $0.attributes.fileName?.contains("log") == true
            })

            if let logArtifact,
               let urlString = logArtifact.attributes.downloadUrl,
               let url = URL(string: urlString) {
                let data = try await api.downloadArtifact(url: url)

                // Decompress and decode off the main actor so large logs don't stall the UI.
                logText = await Task.detached(priority: .userInitiated) {
                    Self.decodeLogText(from: data)
                }.value
            } else {
                logText = "No log artifacts found for this action."
            }
        } catch {
            if Task.isCancelled { return }
            logText = "Failed to load logs: \(error.localizedDescription)"
        }
        isLoadingLog = false
    }

    private nonisolated static func decodeLogText(from data: Data) -> String {
        // Try ZIP extraction first (crash log bundles are ZIP archives)
        if let text = extractTextFromZip(data: data) {
            return text
        // Try decompressing as gzip
        } else if let decompressed = decompressGzip(data: data),
                  let text = String(data: decompressed, encoding: .utf8) {
            return text
        } else if let text = String(data: data, encoding: .utf8) {
            return text
        } else {
            return String(data: data, encoding: .isoLatin1) ?? "Unable to decode log content."
        }
    }

    // MARK: - ZIP Extraction

    private nonisolated static func extractTextFromZip(data: Data) -> String? {
        // Check for ZIP magic number (PK\x03\x04)
        guard data.count >= 22,
              data[data.startIndex] == 0x50,
              data[data.startIndex + 1] == 0x4B,
              data[data.startIndex + 2] == 0x03,
              data[data.startIndex + 3] == 0x04
        else { return nil }

        // Find End of Central Directory record by scanning backwards
        var eocdOffset: Int?
        let searchStart = max(data.startIndex, data.endIndex - 65557)
        for i in stride(from: data.endIndex - 22, through: searchStart, by: -1) {
            if data[i] == 0x50 && data[i + 1] == 0x4B
                && data[i + 2] == 0x05 && data[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
        }

        guard let eocd = eocdOffset else { return nil }

        let entryCount = Int(readUInt16(data, at: eocd + 10))
        let cdOffset = Int(readUInt32(data, at: eocd + 16))

        // Parse central directory entries
        struct ZipEntry {
            let name: String
            let compressionMethod: UInt16
            let compressedSize: Int
            let localHeaderOffset: Int
        }

        var entries: [ZipEntry] = []
        var pos = cdOffset

        for _ in 0..<entryCount {
            guard pos + 46 <= data.count,
                  data[pos] == 0x50, data[pos + 1] == 0x4B,
                  data[pos + 2] == 0x01, data[pos + 3] == 0x02
            else { break }

            let compMethod = readUInt16(data, at: pos + 10)
            let compSize = Int(readUInt32(data, at: pos + 20))
            let nameLen = Int(readUInt16(data, at: pos + 28))
            let extraLen = Int(readUInt16(data, at: pos + 30))
            let commentLen = Int(readUInt16(data, at: pos + 32))
            let localOffset = Int(readUInt32(data, at: pos + 42))

            let nameEnd = pos + 46 + nameLen
            guard nameEnd <= data.count else { break }
            let name = String(data: data[(pos + 46)..<nameEnd], encoding: .utf8) ?? ""

            entries.append(ZipEntry(
                name: name,
                compressionMethod: compMethod,
                compressedSize: compSize,
                localHeaderOffset: localOffset
            ))
            pos = nameEnd + extraLen + commentLen
        }

        // Extract text-like files
        let textExtensions = [".ips", ".log", ".txt", ".json", ".crash"]
        var extractedTexts: [(name: String, content: String)] = []

        for entry in entries {
            let isTextFile = textExtensions.contains(where: { entry.name.lowercased().hasSuffix($0) })
                && !entry.name.hasSuffix("/")
            guard isTextFile, entry.compressedSize > 0 else { continue }

            // Read local file header to find exact data offset
            let lh = entry.localHeaderOffset
            guard lh + 30 <= data.count else { continue }
            let lhNameLen = Int(readUInt16(data, at: lh + 26))
            let lhExtraLen = Int(readUInt16(data, at: lh + 28))
            let dataStart = lh + 30 + lhNameLen + lhExtraLen
            let dataEnd = dataStart + entry.compressedSize
            guard dataEnd <= data.count else { continue }

            let fileData = data[dataStart..<dataEnd]

            var content: String?
            if entry.compressionMethod == 0 {
                // Stored (uncompressed)
                content = String(data: fileData, encoding: .utf8)
            } else if entry.compressionMethod == 8 {
                // Deflate
                if let decompressed = decompressRawDeflate(data: Data(fileData)) {
                    content = String(data: decompressed, encoding: .utf8)
                }
            }

            if let content {
                extractedTexts.append((name: entry.name, content: content))
            }
        }

        guard !extractedTexts.isEmpty else { return nil }

        if extractedTexts.count == 1 {
            return extractedTexts[0].content
        }

        return extractedTexts.map { entry in
            let name = URL(fileURLWithPath: entry.name).lastPathComponent
            return "--- \(name) ---\n\(entry.content)"
        }.joined(separator: "\n\n")
    }

    private nonisolated static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private nonisolated static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private nonisolated static func decompressRawDeflate(data: Data) -> Data? {
        guard !data.isEmpty else { return nil }

        let bufferSize = 65536
        let destinationBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destinationBuffer.deallocate() }

        var stream = compression_stream(
            dst_ptr: destinationBuffer, dst_size: bufferSize,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!, src_size: 0, state: nil
        )
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else { return nil }
        defer { compression_stream_destroy(&stream) }

        var decompressed = Data()
        decompressed.reserveCapacity(data.count * 2)

        data.withUnsafeBytes { rawBuffer in
            guard let sourcePointer = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }

            stream.src_ptr = sourcePointer
            stream.src_size = rawBuffer.count
            stream.dst_ptr = destinationBuffer
            stream.dst_size = bufferSize

            while true {
                let status = compression_stream_process(&stream, 0)
                switch status {
                case COMPRESSION_STATUS_OK:
                    let outputSize = bufferSize - stream.dst_size
                    // Truncated input never reports an end; it just stops making progress.
                    if outputSize == 0 && stream.src_size == 0 { return }
                    if outputSize > 0 {
                        decompressed.append(destinationBuffer, count: outputSize)
                    }
                    stream.dst_ptr = destinationBuffer
                    stream.dst_size = bufferSize
                case COMPRESSION_STATUS_END:
                    let outputSize = bufferSize - stream.dst_size
                    if outputSize > 0 {
                        decompressed.append(destinationBuffer, count: outputSize)
                    }
                    return
                default:
                    return
                }
            }
        }

        return decompressed.isEmpty ? nil : decompressed
    }

    // MARK: - Gzip Decompression

    private nonisolated static func decompressGzip(data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 10, bytes[0] == 0x1f, bytes[1] == 0x8b else { return nil }

        // Optional header fields follow the fixed 10 bytes, as flagged in byte 3 (RFC 1952).
        let flags = bytes[3]
        var offset = 10
        if flags & 0x04 != 0 {
            guard bytes.count >= offset + 2 else { return nil }
            offset += 2 + Int(bytes[offset]) + Int(bytes[offset + 1]) << 8
        }
        for textField: UInt8 in [0x08, 0x10] where flags & textField != 0 {
            guard offset < bytes.count, let end = bytes[offset...].firstIndex(of: 0) else { return nil }
            offset = end + 1
        }
        if flags & 0x02 != 0 {
            offset += 2
        }
        guard offset < bytes.count else { return nil }
        return decompressRawDeflate(data: Data(bytes[offset...]))
    }
}
