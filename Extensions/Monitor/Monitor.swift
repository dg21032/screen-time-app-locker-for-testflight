import DeviceActivity
import Foundation
import LockCore

final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        if activity.rawValue.hasPrefix("relock."),
           let id = UUID(uuidString: String(activity.rawValue.dropFirst("relock.".count))) {
            try? Engine.file.update { state in
                // Allow for a callback a moment early, but ignore one for an older session.
                if !state.isUnlocked(id, now: Date() + 5) { state.relock(id) }
            }
        }
        if activity == Engine.focus { try? Engine.file.update { $0.finishFocus(now: Date()) } }
        try? Engine.applyShields()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        try? Engine.applyShields()
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard let id = UUID(uuidString: event.rawValue) else { return }
        try? Engine.file.update { $0.limitReached(id, now: Date(), calendar: Engine.calendar) }
        try? Engine.applyShields()
    }
}
