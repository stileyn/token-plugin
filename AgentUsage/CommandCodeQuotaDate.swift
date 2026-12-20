import Foundation

struct CommandCodeQuotaDate: Decodable {
    private static let supportedSeconds = 1_000_000_000.0..<10_000_000_000.0
    let value: Date?

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            self.value = QuotaAPIDate.decode(string) ?? Double(string).flatMap(Self.epoch)
        } else {
            self.value = (try? container.decode(Double.self)).flatMap(Self.epoch)
        }
    }

    private static func epoch(_ value: Double) -> Date? {
        let units = [QuotaValues.EpochUnit.seconds, .milliseconds]
        let candidates = units.compactMap { unit -> Date? in
            guard let date = try? QuotaValues.instant(value, unit: unit),
                Self.supportedSeconds.contains(date.timeIntervalSince1970)
            else { return nil }
            return date
        }
        return candidates.count == 1 ? candidates.first : nil
    }
}
