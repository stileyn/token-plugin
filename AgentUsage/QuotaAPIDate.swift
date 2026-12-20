import Foundation

struct QuotaAPIDate: Decodable {
    let value: Date?

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.value = (try? container.decode(String.self)).flatMap(Self.decode)
    }

    static func decode(_ value: String?) -> Date? {
        guard let value else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.isLenient = false
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX"
        if let date = formatter.date(from: value) {
            return date
        }
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return formatter.date(from: value)
    }
}
