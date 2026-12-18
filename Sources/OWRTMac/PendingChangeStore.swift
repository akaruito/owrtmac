import Foundation

struct PendingChangeRecord: Codable, Equatable {
    let routerKey: String
    let deadline: Date
    let uncertain: Bool
}

final class PendingChangeStore: @unchecked Sendable {
    static let shared = PendingChangeStore()
    static let didChangeNotification = Notification.Name("OWRTMacPendingChangeDidChange")

    private let defaults: UserDefaults
    private let defaultsKey = "pendingUCIChanges"
    private let lock = NSLock()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func activeRecord(for routerKey: String, now: Date = Date()) -> PendingChangeRecord? {
        lock.lock()
        var all = loadLocked()
        let beforeCount = all.count
        all = all.filter { $0.value.deadline > now }
        if all.count != beforeCount {
            saveLocked(all)
        }
        let record = all[routerKey]
        lock.unlock()
        return record
    }

    func markPending(routerKey: String, deadline: Date, uncertain: Bool) {
        lock.lock()
        var all = loadLocked().filter { $0.value.deadline > Date() }
        all[routerKey] = PendingChangeRecord(routerKey: routerKey, deadline: deadline, uncertain: uncertain)
        saveLocked(all)
        lock.unlock()
        notify()
    }

    func clear(routerKey: String) {
        lock.lock()
        var all = loadLocked()
        let removed = all.removeValue(forKey: routerKey) != nil
        if removed {
            saveLocked(all)
        }
        lock.unlock()
        if removed {
            notify()
        }
    }

    private func loadLocked() -> [String: PendingChangeRecord] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([String: PendingChangeRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveLocked(_ records: [String: PendingChangeRecord]) {
        if records.isEmpty {
            defaults.removeObject(forKey: defaultsKey)
        } else if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    private func notify() {
        let name = Self.didChangeNotification
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: name, object: nil)
        }
    }
}
