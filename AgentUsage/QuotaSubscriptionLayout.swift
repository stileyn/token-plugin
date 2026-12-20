enum QuotaSubscriptionMove: Equatable, Sendable {
    case adjacent(Int)
    case destination(SubscriptionDropDestination)

    static func before(_ token: String) -> Self {
        .destination(.before(token))
    }

    static func after(_ token: String) -> Self {
        .destination(.after(token))
    }
}

struct QuotaSubscriptionLayout: Equatable, Sendable {
    private(set) var order: [String]
    private(set) var hidden: Set<String>

    var record: QuotaSubscriptionLayoutRecord {
        QuotaSubscriptionLayoutRecord(
            order: self.order,
            hidden: self.order.filter(self.hidden.contains)
        )
    }

    var knownIDs: [String] {
        self.order.filter { QuotaSubscriptionID(token: $0)?.isPersistent == true }
    }

    var visibleKnownIDs: [String] {
        self.knownIDs.filter { !self.hidden.contains($0) }
    }

    init() {
        self.order = []
        self.hidden = []
    }

    init(record: QuotaSubscriptionLayoutRecord) {
        var orderedTokens: [String] = []
        for rawToken in record.order where !orderedTokens.contains(rawToken) {
            orderedTokens.append(rawToken)
        }
        var hiddenTokens = Set<String>()
        for rawToken in record.hidden {
            hiddenTokens.insert(rawToken)
            if !orderedTokens.contains(rawToken) {
                orderedTokens.append(rawToken)
            }
        }
        self.order = orderedTokens
        self.hidden = hiddenTokens
    }

    func isHidden(_ token: String) -> Bool {
        self.hidden.contains(token)
    }

    @discardableResult
    mutating func ensure(
        _ token: String,
        defaultVisible: Bool,
        sorted: Bool
    ) -> (visible: Bool, inserted: Bool) {
        if !self.order.contains(token) {
            self.order.append(token)
            if !defaultVisible {
                self.hidden.insert(token)
            }
            if sorted {
                self.order.sort { first, second in
                    let firstID = QuotaSubscriptionID(token: first)
                    let secondID = QuotaSubscriptionID(token: second)
                    let firstRank = firstID?.defaultRank ?? Int.max
                    let secondRank = secondID?.defaultRank ?? Int.max
                    if firstRank != secondRank {
                        return firstRank < secondRank
                    }
                    return first < second
                }
            }
            return (!self.hidden.contains(token), true)
        }
        return (!self.hidden.contains(token), false)
    }

    @discardableResult
    mutating func setVisible(_ visible: Bool, token: String) -> Bool {
        guard self.order.contains(token) else {
            return false
        }
        if visible {
            return self.hidden.remove(token) != nil
        }
        return self.hidden.insert(token).inserted
    }

    @discardableResult
    mutating func remove(_ token: String) -> Bool {
        guard let index = self.order.firstIndex(of: token) else {
            return false
        }
        self.order.remove(at: index)
        self.hidden.remove(token)
        return true
    }

    @discardableResult
    mutating func moveVisible(_ token: String, _ move: QuotaSubscriptionMove) -> Bool {
        let visible = self.visibleKnownIDs
        guard let sourceIndex = visible.firstIndex(of: token) else {
            return false
        }
        let destination: Int
        switch move {
        case .adjacent(let offset):
            destination = sourceIndex + offset
            guard visible.indices.contains(destination) else {
                return false
            }

        case .destination(let target):
            guard let targetIndex = visible.firstIndex(of: target.targetID) else {
                return false
            }
            let boundary: Int
            switch target {
            case .before:
                boundary = targetIndex

            case .after:
                boundary = targetIndex + 1
            }
            let adjusted = boundary > sourceIndex ? boundary - 1 : boundary
            guard adjusted != sourceIndex else {
                return false
            }
            destination = adjusted
        }
        var reordered = visible
        reordered.remove(at: sourceIndex)
        reordered.insert(token, at: destination)
        return self.applyVisibleOrder(reordered, visible: visible)
    }

    private mutating func applyVisibleOrder(
        _ reordered: [String],
        visible: [String]
    ) -> Bool {
        let visibleTokens = Set(visible)
        let slots = self.order.indices.filter { visibleTokens.contains(self.order[$0]) }
        var next = self.order
        for (slot, token) in zip(slots, reordered) {
            next[slot] = token
        }
        guard next != self.order else {
            return false
        }
        self.order = next
        return true
    }
}
