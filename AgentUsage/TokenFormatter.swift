import Foundation

enum TokenFormatter {
    private static let minimumSignificantDigits = 1
    private static let maximumSignificantDigits = 3

    static func compact(_ value: Int) -> String {
        self.compact(value, locale: .current)
    }

    static func compact(_ value: Int, locale: Locale) -> String {
        value.formatted(
            .number.notation(.compactName)
                .precision(
                    .significantDigits(
                        self.minimumSignificantDigits...self.maximumSignificantDigits
                    )
                )
                .locale(locale)
        )
    }

    static func exact(_ value: Int) -> String {
        self.exact(value, locale: .current)
    }

    static func exact(_ value: Int, locale: Locale) -> String {
        value.formatted(.number.locale(locale))
    }
}
