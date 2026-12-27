import SwiftUI

@MainActor @Observable
final class PlayIcons {
    static let shared = PlayIcons()
    private(set) var images: [String: UIImage] = [:]

    private struct Details: Decodable { let defaultLanguage: String }
    private struct Listing: Decodable {
        struct Icon: Decodable { let url: URL }
        let images: [Icon]?
    }

    private func file(_ package: String) -> URL {
        URL.cachesDirectory.appending(path: "play-\(package).png")
    }

    func load(_ package: String) async {
        guard images[package] == nil, package.wholeMatch(of: /[a-zA-Z0-9_.]+/) != nil else { return }
        let cache = file(package)
        if let image = UIImage(contentsOfFile: cache.path) {
            images[package] = image
            if let date = try? cache.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               date.timeIntervalSinceNow > -86400 { return }
        }
        var listing = URL(string: "https://play.google.com/store/apps/details")!
        listing.append(queryItems: [.init(name: "id", value: package)])
        if let region = Locale.current.region?.identifier {
            listing.append(queryItems: [.init(name: "gl", value: region)])
        }
        guard let (data, response) = try? await URLSession.shared.data(from: listing),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let match = String(decoding: data, as: UTF8.self).firstMatch(of: #/<meta\s+property="og:image"\s+content="([^"]+)"/#),
              let url = URL(string: String(match.1).replacingOccurrences(of: "=s0-br30", with: "=s384")) else { return }
        await download(url, for: package)
    }

    func loadListing(_ package: String, client: ProviderClient, edit: String) async {
        guard let details: Details = try? await client.get("/\(edit)/details"),
              let listing: Listing = try? await client.get("/\(edit)/listings/\(details.defaultLanguage)/icon"),
              let url = listing.images?.first?.url else { return }
        await download(url, for: package)
    }

    private func download(_ url: URL, for package: String) async {
        guard url.scheme == "https", url.host?.hasSuffix(".googleusercontent.com") == true,
              let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: data), !Task.isCancelled else { return }
        images[package] = image
        try? data.write(to: file(package), options: .atomic)
    }
}
