import Foundation

nonisolated struct APIResponse<T: Decodable & Sendable>: Decodable, Sendable {
    let data: T
}

nonisolated struct APIListResponse<T: Decodable & Sendable>: Decodable, Sendable {
    let data: [T]
    let links: APIPaginationLinks?
}

nonisolated struct APIPaginationLinks: Decodable, Sendable {
    let next: String?
}

nonisolated struct APIListResponseWithIncludes<T: Decodable & Sendable, I: Decodable & Sendable>: Decodable, Sendable {
    let data: [T]
    let included: [I]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        data = try container.decode([T].self, forKey: .data)
        included = (try? container.decode([I].self, forKey: .included)) ?? []
    }

    enum CodingKeys: String, CodingKey {
        case data, included
    }
}

nonisolated struct APIRelationship: Codable, Sendable, Hashable {
    let data: APIResourceIdentifier?
}

nonisolated struct APIResourceIdentifier: Codable, Sendable, Hashable {
    let type: String
    let id: String
}
