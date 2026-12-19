#if DEBUG
    import CoreGraphics

    enum SettingsTestPlacement {
        static let environmentKey = "AGENT_USAGE_TEST_SETTINGS_PLACEMENT"
        static let enabledValue = "opposite-anchor"

        static func frame(
            windowFrame: CGRect,
            anchorFrame: CGRect,
            visibleFrame: CGRect,
            obstructionFrame: CGRect?
        ) -> CGRect? {
            let frames =
                [windowFrame, anchorFrame, visibleFrame] + [obstructionFrame].compactMap(\.self)
            guard
                frames.allSatisfy({ frame in
                    !frame.isEmpty
                        && [frame.minX, frame.minY, frame.maxX, frame.maxY].allSatisfy(\.isFinite)
                }), windowFrame.width <= visibleFrame.width,
                windowFrame.height <= visibleFrame.height
            else {
                return nil
            }
            let destination = CGRect(
                x: anchorFrame.midX >= visibleFrame.midX
                    ? visibleFrame.minX : visibleFrame.maxX - windowFrame.width,
                y: anchorFrame.midY >= visibleFrame.midY
                    ? visibleFrame.minY : visibleFrame.maxY - windowFrame.height,
                width: windowFrame.width,
                height: windowFrame.height
            )
            guard visibleFrame.contains(destination), !destination.intersects(anchorFrame),
                obstructionFrame.map({ !destination.intersects($0) }) ?? true
            else {
                return nil
            }
            return destination
        }
    }
#endif
