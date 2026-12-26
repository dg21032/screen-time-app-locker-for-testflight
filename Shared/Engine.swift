import DeviceActivity
import FamilyControls
import Foundation
import LockCore
import ManagedSettings
import UserNotifications

/// Applies LockCore's decisions to iOS. Used by the app and every extension.
enum Engine {
    static let appGroup = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as! String
    static var calendar: Calendar { .current }

    static let file: StateFile = {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            fatalError("App Group \(appGroup) is missing from this target's entitlements")
        }
        return StateFile(directory: dir)
    }()

    // MARK: Shields

    static func store(_ id: UUID) -> ManagedSettingsStore { ManagedSettingsStore(named: .init(id.uuidString)) }

    /// Makes every shield match the saved state. Safe to call any time, from any process.
    static func applyShields() throws { applyShields(try file.read()) }

    static func applyShields(_ state: AppState, now: Date = Date()) {
        for lock in state.locks {
            let store = store(lock.id)
            guard state.shouldShield(lock, now: now, calendar: calendar), let s = lock.activitySelection else {
                store.clearAllSettings()
                continue
            }
            store.shield.applications = s.applicationTokens.isEmpty ? nil : s.applicationTokens
            store.shield.webDomains = s.webDomainTokens.isEmpty ? nil : s.webDomainTokens
            store.shield.applicationCategories = s.categoryTokens.isEmpty ? nil : .specific(s.categoryTokens)
            store.shield.webDomainCategories = s.categoryTokens.isEmpty ? nil : .specific(s.categoryTokens)
        }
        // Otherwise moving the clock forward would skip any wait.
        ManagedSettingsStore().dateAndTime.requireAutomaticDateAndTime = state.locks.isEmpty ? nil : true
    }

    // MARK: Monitoring

    static let daily = DeviceActivityName("daily")
    static func relockName(_ id: UUID) -> DeviceActivityName { .init("relock.\(id.uuidString)") }

    /// Registers daily limits and schedules with iOS. App only: call after locks change.
    static func syncMonitoring(_ state: AppState) throws {
        let center = DeviceActivityCenter()

        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for lock in state.locks where lock.enabled {
            guard case .dailyLimit(let minutes) = lock.rule, let s = lock.activitySelection else { continue }
            events[.init(lock.id.uuidString)] = DeviceActivityEvent(
                applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens,
                threshold: DateComponents(hour: minutes / 60, minute: minutes % 60), includesPastActivity: true)
        }
        if events.isEmpty {
            center.stopMonitoring([daily])
        } else if center.events(for: daily) != events {
            try center.startMonitoring(daily, during: DeviceActivitySchedule(
                intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
                intervalEnd: DateComponents(hour: 23, minute: 59, second: 59), repeats: true), events: events)
        }

        let windows = Dictionary(uniqueKeysWithValues: AppState.windows(in: state.locks).map {
            (DeviceActivityName("window.\($0[0])-\($0[1])"), $0)
        })
        let running = Set(center.activities)
        center.stopMonitoring(running.filter { $0.rawValue.hasPrefix("window.") && windows[$0] == nil })
        for (name, w) in windows where !running.contains(name) {
            try center.startMonitoring(name, during: DeviceActivitySchedule(
                intervalStart: DateComponents(hour: w[0] / 60, minute: w[0] % 60),
                intervalEnd: DateComponents(hour: w[1] / 60, minute: w[1] % 60), repeats: true))
        }

        let now = Date()
        center.stopMonitoring(running.filter { name in
            name.rawValue.hasPrefix("relock.")
                && !state.locks.contains { relockName($0.id) == name && state.isUnlocked($0.id, now: now) }
        })
    }

    /// iOS rejects intervals under 15 minutes, so the interval *starts* when the
    /// session ends. That way sessions can be any length, and its start relocks.
    private static func scheduleRelock(_ id: UUID, at date: Date) throws {
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        try DeviceActivityCenter().startMonitoring(relockName(id), during: DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: date),
            intervalEnd: calendar.dateComponents(parts, from: date + 20 * 60), repeats: false))
    }

    // MARK: Actions

    static func startWait(_ id: UUID, purpose: Purpose) throws {
        let now = Date()
        let (request, name) = try file.update {
            (try $0.startWait(id, purpose: purpose, now: now, calendar: calendar), try $0.lock(id).name)
        }
        notifyReady(id, name: name, request: request)
    }

    static func cancelWait(_ id: UUID) throws {
        try file.update { $0.cancelWait(id, now: Date()) }
        clearNotification(id)
    }

    static func open(_ id: UUID, minutes: Int, intention: String?) throws {
        let state = try file.update { state in
            let until = try state.open(id, minutes: minutes, intention: intention, now: Date(), calendar: calendar)
            // If iOS can't promise to relock, this throws and the lock stays shut.
            try scheduleRelock(id, at: until)
            return state
        }
        clearNotification(id)
        applyShields(state)
    }

    static func relock(_ id: UUID) throws {
        applyShields(try file.update { $0.relock(id); return $0 })
        DeviceActivityCenter().stopMonitoring([relockName(id)])
    }

    static func delete(_ id: UUID) throws {
        let state = try file.update { try $0.delete(id, now: Date()); return $0 }
        store(id).clearAllSettings()
        clearNotification(id)
        applyShields(state)
        try syncMonitoring(state)
    }

    // MARK: Notifications

    static func notifyReady(_ id: UUID, name: String, request: WaitRequest) {
        let content = UNMutableNotificationContent()
        content.title = "Your wait is over"
        content.body = request.purpose == .open ? "Still want \(name)? Tap to choose how long." : "You can change \(name) now."
        content.sound = .default
        content.userInfo = ["lock": id.uuidString]
        let delay = max(1, request.readyAt.timeIntervalSinceNow)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: id.uuidString, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)))
    }

    static func clearNotification(_ id: UUID) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString])
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
    }
}

/// Whatever the user tapped or iOS is shielding.
enum ShieldTarget {
    case app(ApplicationToken), web(WebDomainToken), category(ActivityCategoryToken)
}

extension Lock {
    var activitySelection: FamilyActivitySelection? {
        try? JSONDecoder().decode(FamilyActivitySelection.self, from: selection)
    }

    func covers(_ targets: [ShieldTarget]) -> Bool {
        guard let s = activitySelection else { return false }
        return targets.contains {
            switch $0 {
            case .app(let t): s.applicationTokens.contains(t)
            case .web(let t): s.webDomainTokens.contains(t)
            case .category(let t): s.categoryTokens.contains(t)
            }
        }
    }
}

extension AppState {
    func shielding(_ targets: [ShieldTarget], now: Date = Date()) -> [Lock] {
        locks.filter { shouldShield($0, now: now, calendar: Engine.calendar) && $0.covers(targets) }
    }
}

func waitText(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
}
