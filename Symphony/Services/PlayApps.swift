import Foundation

struct PlayApp: Decodable, Identifiable, Hashable {
    var id: String { packageName }
    var name: String { displayName ?? packageName }
    let packageName: String
    let displayName: String?
}

extension ProviderClient {
    private struct Page: Decodable {
        let apps: [PlayApp]?
        let nextPageToken: String?
    }

    func playApps() async throws -> [PlayApp] {
        var results: [PlayApp] = []
        var page: String?
        repeat {
            var query = URLComponents()
            var items = [URLQueryItem(name: "pageSize", value: "1000")]
            if let page { items.append(URLQueryItem(name: "pageToken", value: page)) }
            query.queryItems = items
            let parameters = (query.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
            let result: Page = try await get("/v1beta1/apps:search?" + parameters)
            results += result.apps ?? []
            page = result.nextPageToken
        } while page?.isEmpty == false
        return results.sorted { ($0.displayName ?? $0.packageName) < ($1.displayName ?? $1.packageName) }
    }
}
