import Foundation

extension QuotaCoordinator {
    func saveKey(_ id: UUID) -> Task<Void, Never>? {
        self.clientSetup.save(
            self.connections[id],
            store: self.reader.secrets,
            preferences: self.preferences
        ) { [weak self] pending, event in
            guard let self else {
                return false
            }
            let accepted = self.clientSetup.keyEvent(
                pending,
                event: event,
                state: self.connections[pending.connectionID],
                preferences: self.preferences
            )
            if accepted, case .created = event {
                self.connections[pending.connectionID]?.savedKey = pending.selectable
            }
            return accepted
        }
    }

    func forgetKey(_ entry: QuotaSavedKey) -> Task<Void, Never>? {
        guard
            let work = self.clientSetup.forget(
                entry,
                store: self.reader.secrets,
                preferences: self.preferences,
                completed: { [weak self] entry, succeeded in
                    guard let self else {
                        return
                    }
                    self.clientSetup.forgot(
                        entry,
                        succeeded: succeeded,
                        preferences: self.preferences
                    )
                }
            )
        else {
            return nil
        }
        for id in self.connections.keys
        where self.connections[id]?.savedKey?.hasSameItem(as: entry) == true {
            self.connections[id]?.savedKey = nil
        }
        return work
    }
}
