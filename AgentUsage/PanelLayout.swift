import CoreGraphics

enum PanelLayout {
    static let preferredWidth: CGFloat = 380

    static func availableHeight(
        anchorFrame: CGRect,
        visibleFrame: CGRect,
        chromeHeight: CGFloat
    ) -> CGFloat {
        let anchorTop = min(anchorFrame.minY, visibleFrame.maxY)
        return max(0, anchorTop - visibleFrame.minY - chromeHeight)
    }

    static func availableSize(
        anchorFrame: CGRect?,
        visibleFrame: CGRect?,
        preferredWidth: CGFloat,
        chromeHeight: CGFloat
    ) -> CGSize? {
        guard let anchorFrame, let visibleFrame,
            !anchorFrame.isNull, !anchorFrame.isInfinite, !anchorFrame.isEmpty,
            !visibleFrame.isNull, !visibleFrame.isInfinite, !visibleFrame.isEmpty,
            preferredWidth > 0, chromeHeight >= 0
        else {
            return nil
        }
        let width = min(preferredWidth, visibleFrame.width)
        let height = self.availableHeight(
            anchorFrame: anchorFrame,
            visibleFrame: visibleFrame,
            chromeHeight: chromeHeight
        )
        guard width > 0, height > 0 else {
            return nil
        }
        return CGSize(width: width, height: height)
    }

    static func height(contentHeight: CGFloat, availableHeight: CGFloat) -> CGFloat {
        min(contentHeight, max(0, availableHeight))
    }
}
