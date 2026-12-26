import Foundation

/// App Store Connect dates, which come with or without fractional seconds.
enum APIDate {
    private static let formatterWithFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let formatter = ISO8601DateFormatter()

    static func parse(_ string: String) -> Date? {
        formatterWithFractional.date(from: string) ?? formatter.date(from: string)
    }

    static func displayText(_ string: String) -> String {
        parse(string)?.formatted(date: .abbreviated, time: .shortened) ?? string
    }
}
