import CoreGraphics

enum SubscriptionDropGeometry {
    static func acceptsDrop(
        source: String?,
        visibleIDs: [String],
        hasProviders: Bool
    ) -> Bool {
        guard let source, visibleIDs.contains(source), hasProviders else {
            return false
        }
        return true
    }

    static func insertionIndex(locationY: CGFloat, frames: [CGRect]) -> Int {
        var index = AccountLimitMetrics.zero
        for frame in frames {
            if locationY >= frame.midY {
                index += AccountLimitMetrics.one
            } else {
                break
            }
        }
        return min(max(index, AccountLimitMetrics.zero), frames.count)
    }

    static func markerY(target: Int, frames: [CGRect]) -> CGFloat? {
        guard !frames.isEmpty else {
            return nil
        }
        if target <= AccountLimitMetrics.zero {
            return frames[AccountLimitMetrics.zero].minY
        }
        if target >= frames.count {
            return frames[frames.count - AccountLimitMetrics.one].maxY
        }
        return (frames[target - AccountLimitMetrics.one].maxY + frames[target].minY)
            / AccountLimitMetrics.midpointDivisor
    }
}
