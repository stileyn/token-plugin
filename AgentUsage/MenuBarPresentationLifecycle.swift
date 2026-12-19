struct MenuBarPresentationLifecycle {
    private var generation: UInt64 = 0
    private var activeGeneration: UInt64?

    mutating func present(
        prepare: () -> Bool,
        show: () -> Bool,
        cancelSession: () -> Void,
        endProbe: () -> Void,
        presentationStarted: () -> Void
    ) {
        let activation = self.begin()
        guard prepare(), show() else {
            self.abort(activation, cancelSession: cancelSession, endProbe: endProbe)
            return
        }
        if self.complete(activation) {
            presentationStarted()
        }
    }

    mutating func begin() -> UInt64 {
        self.generation &+= 1
        self.activeGeneration = self.generation
        return self.generation
    }

    @discardableResult
    mutating func complete(_ generation: UInt64) -> Bool {
        guard self.activeGeneration == generation else {
            return false
        }
        self.activeGeneration = nil
        return true
    }

    mutating func abort(
        _ generation: UInt64,
        cancelSession: () -> Void,
        endProbe: () -> Void
    ) {
        guard self.activeGeneration == generation else {
            return
        }
        self.activeGeneration = nil
        endProbe()
        cancelSession()
    }
}
