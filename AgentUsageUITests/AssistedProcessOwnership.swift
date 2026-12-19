import Foundation

final class AssistedProcessReference {
    let processIdentifier: Int32
    let bundleURL: URL?
    let launchDate: Date?
    private let identity: AnyObject
    private let terminated: () -> Bool
    private let sameInstance: (AnyObject, AnyObject) -> Bool

    var isTerminated: Bool { self.terminated() }

    init(
        processIdentifier: Int32,
        bundleURL: URL?,
        launchDate: Date?,
        identity: AnyObject,
        terminated: @escaping () -> Bool,
        sameInstance: @escaping (AnyObject, AnyObject) -> Bool
    ) {
        self.processIdentifier = processIdentifier
        self.bundleURL = bundleURL
        self.launchDate = launchDate
        self.identity = identity
        self.terminated = terminated
        self.sameInstance = sameInstance
    }

    func isSameInstance(as other: AssistedProcessReference) -> Bool {
        self.sameInstance(self.identity, other.identity)
    }
}

struct AssistedProcessOwnership {
    let expectedBundleURL: URL
    private(set) var retained: AssistedProcessReference?
    private(set) var isInvalidated = false

    mutating func bind(_ candidates: [AssistedProcessReference]) -> Bool {
        guard self.retained == nil,
            !self.isInvalidated,
            candidates.count == 1,
            let candidate = candidates.first,
            self.isExpected(candidate),
            !candidate.isTerminated
        else {
            return false
        }
        self.retained = candidate
        return true
    }

    mutating func validate(_ candidates: [AssistedProcessReference]) -> Bool {
        guard !self.isInvalidated,
            let retained,
            !retained.isTerminated,
            candidates.count == 1,
            let candidate = candidates.first,
            self.isExpected(candidate),
            !candidate.isTerminated,
            retained.isSameInstance(as: candidate)
        else {
            self.invalidate()
            return false
        }
        return true
    }

    mutating func invalidate() {
        self.retained = nil
        self.isInvalidated = true
    }

    mutating func cancel() {
        self.invalidate()
    }

    private func isExpected(_ candidate: AssistedProcessReference) -> Bool {
        candidate.bundleURL?.standardizedFileURL == self.expectedBundleURL.standardizedFileURL
    }
}
