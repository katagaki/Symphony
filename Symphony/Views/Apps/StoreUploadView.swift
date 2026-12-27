import SwiftUI
import UniformTypeIdentifiers

struct StoreUploadView: View {
    @Environment(AuthenticationManager.self) private var auth
    @Environment(\.dismiss) private var dismiss
    let app: CiApp
    @State var platform: AppBuild.Platform
    let completed: (AppBuild.Platform) -> Void
    @State private var importing = false
    @State private var file: URL?
    @State private var version = ""
    @State private var number = ""
    @State private var busy = false
    @State private var progress = 0.0
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { importing = true } label: {
                        if let file { Text(file.lastPathComponent) }
                        else { Label("Choose IPA or PKG", systemImage: "doc.badge.plus") }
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
            .modifier(StorePlatformBar(selection: $platform))
            .navigationTitle("Upload Build")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button(role: .cancel) { dismiss() }
                Button(role: .confirm) { Task { await upload() } }
                    .disabled(file?.pathExtension.lowercased() != (platform == .macOS ? "pkg" : "ipa") ||
                              version.wholeMatch(of: /[0-9]+(\.[0-9]+){0,2}/) == nil ||
                              number.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .disabled(busy)
            .interactiveDismissDisabled(busy)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
                do {
                    let url = try result.get()
                    let ext = url.pathExtension.lowercased()
                    guard ext == "pkg" || ext == "ipa" else {
                        error = String(localized: "Choose an IPA or PKG file.")
                        return
                    }
                    error = nil
                    file = url
                    if ext == "pkg" { platform = .macOS }
                    else if platform == .macOS { platform = .iOS }
                } catch { self.error = error.localizedDescription }
            }
        }
    }

    private func upload() async {
        guard !busy, let api = auth.api, let file else { return }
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
