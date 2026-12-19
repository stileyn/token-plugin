import SwiftUI

struct AdaptivePeriodRowLayout: Layout {
    let columnCount: Int
    let minimumRowWidth: CGFloat
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat

    private func layoutMetrics(for width: CGFloat) -> (columns: Int, columnWidth: CGFloat) {
        let available = max(width, 0)
        let columns = available >= self.minimumRowWidth ? self.columnCount : 1
        let gaps = CGFloat(columns - 1) * self.columnSpacing
        let columnWidth = max((available - gaps) / CGFloat(columns), 0)
        return (columns, columnWidth)
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let width = proposal.width ?? self.minimumRowWidth
        let metrics = self.layoutMetrics(for: width)
        if metrics.columns == 1 {
            let heights = subviews.map { item in
                item.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            }
            let height =
                heights.reduce(0, +)
                + CGFloat(max(subviews.count - 1, 0)) * self.rowSpacing
            return CGSize(width: width, height: height)
        }
        let heights = subviews.map { item in
            item.sizeThatFits(ProposedViewSize(width: metrics.columnWidth, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        let metrics = self.layoutMetrics(for: bounds.width)
        if metrics.columns == 1 {
            var originY = bounds.minY
            for subview in subviews {
                let height = subview.sizeThatFits(
                    ProposedViewSize(width: bounds.width, height: nil)
                ).height
                subview.place(
                    at: CGPoint(x: bounds.minX, y: originY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: height)
                )
                originY += height + self.rowSpacing
            }
            return
        }
        for (index, subview) in subviews.enumerated() {
            let originX =
                bounds.minX + CGFloat(index) * (metrics.columnWidth + self.columnSpacing)
            let height = subview.sizeThatFits(
                ProposedViewSize(width: metrics.columnWidth, height: nil)
            ).height
            subview.place(
                at: CGPoint(x: originX, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: metrics.columnWidth, height: height)
            )
        }
    }
}

struct AdaptivePeriodGridLayout: Layout {
    let minimumColumnWidth: CGFloat
    let columnOptions: [Int]
    let columnSpacing: CGFloat
    let rowSpacing: CGFloat

    private func columns(for width: CGFloat) -> Int {
        let available = max(width, 0)
        return self.columnOptions.first { columns in
            let required =
                CGFloat(columns) * self.minimumColumnWidth
                + CGFloat(columns - 1) * self.columnSpacing
            return available >= required
        } ?? 1
    }

    private func columnWidth(for width: CGFloat, columns: Int) -> CGFloat {
        max(
            (max(width, 0) - CGFloat(columns - 1) * self.columnSpacing) / CGFloat(columns),
            0
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let minimumFourColumnWidth =
            CGFloat(self.columnOptions.first ?? 1) * self.minimumColumnWidth
            + CGFloat((self.columnOptions.first ?? 1) - 1) * self.columnSpacing
        let width = proposal.width ?? minimumFourColumnWidth
        let columns = self.columns(for: width)
        let cellWidth = self.columnWidth(for: width, columns: columns)
        let rowCount = (subviews.count + columns - 1) / columns
        var rowHeights: [CGFloat] = []
        for row in 0..<rowCount {
            let start = row * columns
            let end = min(start + columns, subviews.count)
            let heights = subviews[start..<end].map { item in
                item.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
            }
            rowHeights.append(heights.max() ?? 0)
        }
        let height =
            rowHeights.reduce(0, +)
            + CGFloat(max(rowCount - 1, 0)) * self.rowSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        let columns = self.columns(for: bounds.width)
        let cellWidth = self.columnWidth(for: bounds.width, columns: columns)
        var originY = bounds.minY
        var index = 0
        while index < subviews.count {
            let rowEnd = min(index + columns, subviews.count)
            let row = subviews[index..<rowEnd]
            let heights = row.map { item in
                item.sizeThatFits(ProposedViewSize(width: cellWidth, height: nil)).height
            }
            let rowHeight = heights.max() ?? 0
            for (column, subview) in row.enumerated() {
                let originX =
                    bounds.minX + CGFloat(column) * (cellWidth + self.columnSpacing)
                subview.place(
                    at: CGPoint(x: originX, y: originY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: cellWidth, height: rowHeight)
                )
            }
            originY += rowHeight + self.rowSpacing
            index += columns
        }
    }
}

struct FlexibleRegionLayout: Layout {
    let flexibleIndex: Int
    let minimumFlexibleHeight: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) -> CGSize {
        let measurementProposal = ProposedViewSize(width: proposal.width, height: nil)
        let dimensions = subviews.map { $0.dimensions(in: measurementProposal) }
        let fixedHeight = dimensions.enumerated().reduce(CGFloat.zero) { result, item in
            item.offset == self.flexibleIndex ? result : result + item.element.height
        }
        let flexibleHeight = dimensions[self.flexibleIndex].height
        let naturalHeight = fixedHeight + flexibleHeight
        let minimumHeight = fixedHeight + self.minimumFlexibleHeight
        let proposedHeight = proposal.height ?? minimumHeight
        let height = max(
            minimumHeight,
            min(naturalHeight, proposedHeight)
        )
        let width = proposal.width ?? dimensions.map(\.width).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal _: ProposedViewSize,
        subviews: Subviews,
        cache _: inout ()
    ) {
        let measurementProposal = ProposedViewSize(width: bounds.width, height: nil)
        let dimensions = subviews.map { $0.dimensions(in: measurementProposal) }
        let fixedHeight = dimensions.enumerated().reduce(CGFloat.zero) { result, item in
            item.offset == self.flexibleIndex ? result : result + item.element.height
        }
        let flexibleHeight = max(0, bounds.height - fixedHeight)
        var originY = bounds.minY
        for (index, subview) in subviews.enumerated() {
            let height =
                index == self.flexibleIndex
                ? flexibleHeight : dimensions[index].height
            subview.place(
                at: CGPoint(x: bounds.minX, y: originY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: height)
            )
            originY += height
        }
    }
}
