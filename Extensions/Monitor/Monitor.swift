import DeviceActivity
import Foundation
import LockCore

/// iOS runs this in the background. What happens on each callback is decided in `Sessions`, where it's tested.
final class MonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        Engine.alarm(activity, .started)
    }

    override func intervalWillEndWarning(for activity: DeviceActivityName) {
        super.intervalWillEndWarning(for: activity)
        Engine.alarm(activity, .warned)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        Engine.alarm(activity, .ended)
    }

    override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
        super.eventDidReachThreshold(event, activity: activity)
        guard activity == Engine.daily, let id = UUID(uuidString: event.rawValue) else { return Engine.alarm(activity, .used) }
        try? Engine.file.update { $0.limitReached(id, now: Date(), calendar: Engine.calendar) }
        try? Engine.applyShields()
    }
}
