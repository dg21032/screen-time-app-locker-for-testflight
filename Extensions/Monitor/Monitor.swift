import DeviceActivity
import Foundation
import LockCore

/// iOS runs this in the background. Every callback does the same safe thing: shut what is due, then match the shields.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        Engine.expire(activity == Engine.backup ? "Backup start" : "On time")
    }

    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        Engine.expire(activity == Engine.backup ? "Backup" : "Second try")
        if activity == Engine.backup { watchTheRest() }
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        Engine.expire("Last try")
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        if activity == Engine.backup { return Engine.expire("Use of the app") }
        guard let id = UUID(uuidString: event.rawValue) else { return }
        try? Engine.file.update { $0.limitReached(id, now: Date(), calendar: Engine.calendar) }
        try? Engine.applyShields()
    }

    /// Other sessions may end later. Leaves out one about to end, which its own callbacks handle, so this can't go round and round.
    private func watchTheRest() {
        guard let state = try? Engine.file.read() else { return }
        let now = Date(), ends = Array(state.openSessions(now: now).values) + [state.focusEnd(now: now)].compactMap { $0 }
        if let next = ends.min(), next > now + 30 { try? Engine.armBackup(state) }
    }
}
