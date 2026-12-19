import CoreGraphics
import Testing

private let kLayoutTolerance: CGFloat = 0.5

extension PeriodControlLayoutTests {
    func assertHorizontalPrimaryRow(
        _ frames: [String: CGRect],
        contentWidths: [String: CGFloat]
    ) throws {
        let primary = ["day", "week", "month"]
        let day = try #require(frames["period-day"])
        let week = try #require(frames["period-week"])
        let month = try #require(frames["period-month"])
        let all = try #require(frames["period-all"])
        #expect(abs(day.width - week.width) <= 1)
        #expect(abs(week.width - month.width) <= 1)
        #expect(abs(day.midY - week.midY) <= 1)
        #expect(abs(week.midY - month.midY) <= 1)
        #expect(day.maxX <= week.minX)
        #expect(week.maxX <= month.minX)
        #expect(month.maxY <= all.minY)
        #expect(all.width + kLayoutTolerance >= month.maxX - day.minX)
        for id in primary {
            let button = try #require(frames["period-\(id)"])
            let required = try #require(contentWidths[id])
            #expect(button.width >= required)
            try self.assertControl(id, frames: frames, prefix: "period")
        }
    }
}
