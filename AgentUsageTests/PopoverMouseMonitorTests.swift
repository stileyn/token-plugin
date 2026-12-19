import AppKit
import Foundation
import XCTest

private final class MonitorRemovalCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { self.lock.withLock { self.count } }

    func increment() { self.lock.withLock { self.count += 1 } }
}

@MainActor
private final class PopoverTestWindow: NSWindow {
    var testParent: NSWindow?
    var testSheetParent: NSWindow?

    override var parent: NSWindow? {
        get { self.testParent }
        set { self.testParent = newValue }
    }

    override var sheetParent: NSWindow? { self.testSheetParent }
}

@MainActor
final class PopoverMouseMonitorTests: XCTestCase {
    func testInjectedExternalMouseDownDismissesOnceWithOnlyMouseMask() {
        let removals = MonitorRemovalCount()
        var callback: (@MainActor () -> Void)?
        var mask: NSEvent.EventTypeMask = []
        var shown = true
        var cancellations = 0
        let monitor = PopoverMouseMonitor(
            install: { requested, handler in
                mask = requested
                callback = handler
                return NSObject()
            },
            remove: { _ in removals.increment() }
        )
        monitor.start {
            shown = false
            cancellations += 1
        }
        XCTAssertEqual(mask, [.leftMouseDown, .rightMouseDown, .otherMouseDown])
        callback?()
        callback?()
        XCTAssertFalse(shown)
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(removals.value, 1)
        monitor.stop()
        XCTAssertEqual(removals.value, 1)
    }

    func testCloseReopenAndLateDeliveryCannotDismissNewPresentation() {
        let removals = MonitorRemovalCount()
        var callbacks: [@MainActor () -> Void] = []
        var cancellations = 0
        let monitor = PopoverMouseMonitor(
            install: { _, handler in
                callbacks.append(handler)
                return NSObject()
            },
            remove: { _ in removals.increment() }
        )
        monitor.start { cancellations += 1 }
        monitor.stop()
        monitor.stop()
        monitor.start { cancellations += 1 }
        callbacks[0]()
        XCTAssertEqual(cancellations, 0)
        XCTAssertEqual(removals.value, 1)
        callbacks[1]()
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(removals.value, 2)
    }

    func testFailedRegistrationClearsIdentityAndCanReopenWithoutRetry() {
        let removals = MonitorRemovalCount()
        var callbacks: [@MainActor () -> Void] = []
        var cancellations = 0
        let monitor = PopoverMouseMonitor(
            install: { _, handler in
                callbacks.append(handler)
                return callbacks.count == 1 ? nil : NSObject()
            },
            remove: { _ in removals.increment() }
        )
        monitor.start { cancellations += 1 }
        callbacks[0]()
        XCTAssertEqual(cancellations, 0)
        XCTAssertEqual(callbacks.count, 1)
        XCTAssertEqual(removals.value, 0)
        monitor.start { cancellations += 1 }
        callbacks[0]()
        XCTAssertEqual(cancellations, 0)
        callbacks[1]()
        XCTAssertEqual(cancellations, 1)
        XCTAssertEqual(removals.value, 1)
    }

    func testTeardownRemovesObserverAndQueuedCallbackDoesNothing() {
        let removals = MonitorRemovalCount()
        var callback: (@MainActor () -> Void)?
        var cancellations = 0
        var monitor: PopoverMouseMonitor? = PopoverMouseMonitor(
            install: { _, handler in
                callback = handler
                return NSObject()
            },
            remove: { _ in removals.increment() }
        )
        monitor?.start { cancellations += 1 }
        monitor = nil
        XCTAssertEqual(removals.value, 1)
        callback?()
        XCTAssertEqual(cancellations, 0)
    }

    func testOutsideMouseDownClosesAndReturnsOriginalEvent() throws {
        let panel = self.makeWindow()
        let destination = self.makeWindow()
        var dismissals = 0
        for type in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
            let event = try self.mouseDown(type: type, window: destination)
            let returned = MenuBarShortcutRouter.outsideMouseDown(
                event,
                isPanelShown: true,
                panel: panel,
                isOnStatusItem: false
            ) { dismissals += 1 }
            XCTAssertIdentical(returned, event)
        }
        XCTAssertEqual(dismissals, 3)
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(destination.isVisible)
    }

    func testPanelChildrenSheetsAndRobotKeepOriginalEventWithoutDismissal() throws {
        let panel = self.makeWindow()
        let child = self.makeWindow()
        child.testParent = panel
        let sheet = self.makeWindow()
        sheet.testSheetParent = child
        var dismissals = 0
        for window in [panel, child, sheet] {
            let event = try self.mouseDown(type: .leftMouseDown, window: window)
            let returned = MenuBarShortcutRouter.outsideMouseDown(
                event,
                isPanelShown: true,
                panel: panel,
                isOnStatusItem: false
            ) { dismissals += 1 }
            XCTAssertIdentical(returned, event)
        }
        let robotEvent = try self.mouseDown(type: .leftMouseDown, window: self.makeWindow())
        let returned = MenuBarShortcutRouter.outsideMouseDown(
            robotEvent,
            isPanelShown: true,
            panel: panel,
            isOnStatusItem: true
        ) { dismissals += 1 }
        XCTAssertIdentical(returned, robotEvent)
        XCTAssertEqual(dismissals, 0)
    }

    func testHiddenOrMissingPanelDoesNotDismiss() throws {
        let event = try self.mouseDown(type: .leftMouseDown, window: self.makeWindow())
        var dismissals = 0
        let panel = self.makeWindow()
        for (shown, currentPanel) in [(false, panel), (false, nil), (true, nil)] {
            let returned = MenuBarShortcutRouter.outsideMouseDown(
                event,
                isPanelShown: shown,
                panel: currentPanel,
                isOnStatusItem: false
            ) { dismissals += 1 }
            XCTAssertIdentical(returned, event)
        }
        XCTAssertEqual(dismissals, 0)
    }

    private func makeWindow() -> PopoverTestWindow {
        PopoverTestWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
    }

    private func mouseDown(type: NSEvent.EventType, window: NSWindow) throws -> NSEvent {
        let event = NSEvent.mouseEvent(
            with: type,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 0
        )
        return try XCTUnwrap(event)
    }
}
