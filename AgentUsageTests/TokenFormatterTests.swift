import Foundation
import Testing

struct TokenFormatterTests {
    @Test
    func formatsCompactAndExactValues() {
        let locale = Locale(identifier: "en_US")

        #expect(TokenFormatter.compact(240, locale: locale) == "240")
        #expect(TokenFormatter.compact(1_200, locale: locale) == "1.2K")
        #expect(TokenFormatter.compact(4_561_234_567, locale: locale) == "4.56B")
        #expect(TokenFormatter.exact(4_561_234_567, locale: locale) == "4,561,234,567")
    }
}
