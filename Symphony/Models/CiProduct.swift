import Foundation

nonisolated struct CiProduct: Decodable, Identifiable, Sendable {
    let id: String
    let relationships: Relationships?

    nonisolated struct Relationships: Decodable, Sendable {
        let app: APIRelationship?
    }
}
