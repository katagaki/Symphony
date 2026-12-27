import SwiftUI
import UniformTypeIdentifiers

private extension AppBuild.Platform {
    var uploadExtension: String { self == .macOS ? "pkg" : "ipa" }
}

private extension StorePlatforms {
    var requiredExtension: String? {
        let extensions = Set(available.map(\.uploadExtension))
        return extensions.count == 1 ? extensions.first : nil
    }

    func uploadTarget(for file: URL) -> AppBuild.Platform? {
        let ext = file.pathExtension.lowercased()
        let compatible = available.filter { $0.uploadExtension == ext }
        if let selected, compatible.contains(selected) { return selected }
        return compatible.first
    }
}

struct StoreUploadView: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let app: CiApp
    @State var platforms: StorePlatforms
    let completed: (AppBuild.Platform) -> Void
    @State private var importing = false
    @State private var file: URL?
    @State private var version = ""
    @State private var number = ""
    @State private var busy = false
    @State private var progress = 0.0
    @State private var error: String?

    private var uploadPlatform: AppBuild.Platform? {
        guard let file, let platform = platforms.selected,
              file.pathExtension.lowercased() == platform.uploadExtension else { return nil }
        return platform
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if platforms.available.count == 1, let platform = platforms.selected {
                        LabeledContent("Platform", value: platform.displayName)
                    }
                    Button { importing = true } label: {
                        if let file {
                            Text(file.lastPathComponent)
                        } else if let ext = platforms.requiredExtension {
                            Label("Choose \(ext.uppercased())", systemImage: "doc.badge.plus")
                        } else {
                            Label("Choose IPA or PKG", systemImage: "doc.badge.plus")
                        }
                    }
                    TextField("Version", text: $version)
                    TextField("Build number", text: $number)
                } header: {
                    Text(app.attributes.name)
                } footer: {
                    Text("Enter the version and build number from the signed file. Keep Forge open until upload finishes.")
                }
                .keyboardType(.numbersAndPunctuation)
                if busy { ProgressView(value: progress) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .modifier(StorePlatformBar(platforms: $platforms))
            .navigationTitle("Upload Build")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(role: .cancel) { dismiss() }
                Button(role: .confirm) { Task { await upload() } }
                    .disabled(uploadPlatform == nil ||
                              version.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) == nil ||
                              number.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                do {
                    let url = try result.get()
                    guard let target = platforms.uploadTarget(for: url) else {
                        file = nil
                        if let ext = platforms.requiredExtension {
                            error = String(localized: "Choose a .\(ext) file.")
                        } else {
                            error = String(localized: "Choose an IPA or PKG file.")
                        }
                        return
                    }
                    error = nil
                    file = url
                    platforms.selected = target
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func upload() async {
        guard !busy, let api = auth.api, let file, let platform = uploadPlatform else { return }
        busy = true
        progress = 0
        error = nil
        defer { busy = false }
        do {
            try await api.uploadBuild(appID: app.id, file: file, platform: platform.rawValue, version: version,
                                      number: number.trimmingCharacters(in: .whitespaces)) { progress = $0 }
            completed(platform)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
