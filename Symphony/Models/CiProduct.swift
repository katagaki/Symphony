import Foundation

nonisolated struct CiProduct: Decodable, Identifiable, Sendable {
    let id: String
    let attributes: Attributes
    let relationships: Relationships?

    nonisolated struct Attributes: Decodable, Sendable {
        let name: String
        let createdDate: String?
        let productType: String?
    }

    nonisolated struct Relationships: Decodable, Sendable {
        let app: ResourceRelationship?

        nonisolated struct ResourceRelationship: Decodable, Sendable {
            let data: APIResourceIdentifier?
        }
    }
}
