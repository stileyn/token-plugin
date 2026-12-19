import AppKit

@MainActor
final class PopoverMouseMonitor {
    private let install: (NSEvent.EventTypeMask, @escaping @MainActor () -> Void) -> Any?
    private let remove: @Sendable (Any) -> Void
    private var generation: UUID?
    nonisolated(unsafe) private var monitor: Any?

    convenience init() {
        self.init(
            install: { mask, callback in
                NSEvent.addGlobalMonitorForEvents(matching: mask) { _ in
                    MainActor.assumeIsolated { callback() }
                }
            },
            remove: NSEvent.removeMonitor
        )
    }

    init(
        install: @escaping (NSEvent.EventTypeMask, @escaping @MainActor () -> Void) -> Any?,
        remove: @escaping @Sendable (Any) -> Void
    ) {
        self.install = install
        self.remove = remove
    }

    func start(dismiss: @escaping @MainActor () -> Void) {
        self.stop()
        let identity = UUID()
        self.generation = identity
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let installed = self.install(mask) { [weak self] in
            guard let self, self.generation == identity else {
                return
            }
            self.stop()
            dismiss()
        }
        guard self.generation == identity else {
            if let installed { self.remove(installed) }
            return
        }
        self.monitor = installed
        if installed == nil { self.generation = nil }
    }

    func stop() {
        self.generation = nil
        let installed = self.monitor
        self.monitor = nil
        if let installed { self.remove(installed) }
    }

    deinit {
        if let monitor = self.monitor { self.remove(monitor) }
    }
}
