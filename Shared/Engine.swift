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

    #if DEBUG
    /// Tests run in a simulator, where Screen Time doesn't work.
    static let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")
    #else
    static let isDemo = false
    #endif

    static let directory: URL = {
        if isDemo { return FileManager.default.temporaryDirectory }
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            fatalError("App Group \(appGroup) is missing from this target's entitlements")
        }
        return dir
    }()
    static let file = StateFile(directory: directory)
    /// App only. Kept apart so the extensions never load it.
    static let learning = JSONFile(directory: directory, name: "learning") {
        LearnState(earlier: try file.read().learned, now: Date(), calendar: calendar)
    }

    /// App only, and apart from the lessons so finishing one doesn't rewrite every page.
    static let notes = JSONFile(directory: directory, name: "notes") { NotesLibrary() }

    // MARK: Shields

    static func store(_ id: UUID) -> ManagedSettingsStore { ManagedSettingsStore(named: .init(id.uuidString)) }

    /// Makes every shield match the saved state. Safe to call any time, from any process.
    static func applyShields() throws { applyShields(try file.read()) }

    static func applyShields(_ state: AppState, now: Date = Date()) {
        if isDemo { return }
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

    /// Puts right anything a missed background callback left behind. Holds the file's lock throughout, so it can't
    /// undo a lock that's being opened at the same moment.
    static func repair() throws {
        expire("Opening Holdfast")
        try file.update { state in
            applyShields(state)
            try syncMonitoring(state)
        }
    }

    // MARK: Requests from a locked app

    static let requested = appGroup + ".requested"

    static func request(_ route: Route) {
        _ = try? file.update { $0.route = route }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init(requested as CFString), nil, nil, true)
    }

    // MARK: Monitoring

    static let daily = DeviceActivityName("daily")
    static func relockName(_ id: UUID) -> DeviceActivityName { .init("relock.\(id.uuidString)") }

    /// Registers daily limits and schedules with iOS. App only: call after locks change.
    static func syncMonitoring(_ state: AppState) throws {
        if isDemo { return }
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
        let open = state.openSessions(now: now), relocks = Dictionary(uniqueKeysWithValues: open.map { (relockName($0.key), $0.value) })
        center.stopMonitoring(running.filter { $0.rawValue.hasPrefix("relock.") && relocks[$0] == nil })
        // In case iOS dropped one.
        for (name, end) in relocks where !running.contains(name) { try callBack(name, at: end) }
        if open.isEmpty, state.focusEnd(now: now) == nil { center.stopMonitoring([backup]) } else if !running.contains(backup) { try? armBackup(state) }
    }

    // iOS can deliver a callback late, early or never, and one missed callback used to leave an app open. So a session
    // has several independent ones, and each of them only shuts what is really due (`AppState.expire`):
    // - `relock.<id>`: at the end, again a minute later, and 16 minutes later
    // - `backup`: at the end, then 1, 2, 4, 8 and 15 minutes later while the opened apps are still in use
    // They're all set at the start, because one that iOS skips can't set the next.

    /// iOS rejects intervals under 15 minutes, so the interval *starts* when the
    /// session ends. That way sessions can be any length, and its start relocks.
    private static func callBack(_ name: DeviceActivityName, at date: Date) throws {
        if isDemo { return }
        let parts: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
        try DeviceActivityCenter().startMonitoring(name, during: DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: date),
            intervalEnd: calendar.dateComponents(parts, from: date + 16 * 60), repeats: false, warningTime: DateComponents(minute: 15)))
    }

    static let backup = DeviceActivityName("backup")

    /// Minutes of extra use after which the apps are checked again. Events don't count toward iOS's limit of 20 schedules.
    private static let extraUse = [0, 1, 2, 4, 8, 15]

    /// Watches the session that ends first. Its warning comes at the end, and the interval goes on for long enough to count
    /// the extra use, which also keeps it over iOS's minimum of 15 minutes.
    static func armBackup(_ state: AppState) throws {
        if isDemo { return }
        let now = Date(), open = state.openSessions(now: now)
        guard let next = (Array(open.values) + [state.focusEnd(now: now)].compactMap { $0 }).min() else { return }
        // Without the date, unlike `callBack`: developers report that iOS skips some schedules that have one.
        let parts: Set<Calendar.Component> = [.hour, .minute, .second]
        let end = next + 17 * 60
        var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
        for lock in state.locks {
            guard let until = open[lock.id], let s = lock.activitySelection else { continue }
            let minutes = max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
            for extra in extraUse {
                let total = minutes + extra
                events[.init("\(lock.id.uuidString).\(extra)")] = DeviceActivityEvent(
                    applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens,
                    threshold: DateComponents(hour: total / 60, minute: total % 60))
            }
        }
        try DeviceActivityCenter().startMonitoring(backup, during: DeviceActivitySchedule(
            intervalStart: calendar.dateComponents(parts, from: now), intervalEnd: calendar.dateComponents(parts, from: end), repeats: false,
            warningTime: DateComponents(minute: 17)), events: events)
    }

    /// Shuts whatever is due. `source` says which callback got here, for the testers' log.
    static func expire(_ source: String) {
        let now = Date()
        guard let (state, done) = try? file.update({ s in let done = s.expire(now: now); return (s, done) }) else { return }
        applyShields(state)
        dropReminders(Array(done.keys))
        if let first = done.values.min() { note("\(source), \(Int(now.timeIntervalSince(first)))s after the end", now) }
    }

    // MARK: Testers' log

    private static let notesKey = "relocks"
    private static var shared: UserDefaults? { UserDefaults(suiteName: appGroup) }
    /// When the last few sessions really ended. No app names, and it never leaves the phone.
    static var relocks: [String] { shared?.stringArray(forKey: notesKey) ?? [] }
    private static func note(_ text: String, _ now: Date) {
        shared?.set(Array(([now.formatted(date: .omitted, time: .standard) + ": " + text] + relocks).prefix(8)), forKey: notesKey)
    }

    // MARK: Actions

    /// Several locks can cover one app, so they wait and open together, or not at all.
    static func startWait(_ ids: [UUID], purpose: Purpose) throws -> WaitRequest {
        try file.update { try $0.startWaits(ids, purpose: purpose, now: Date(), calendar: calendar) }
    }

    static func open(_ ids: [UUID], minutes: Int, intention: String?) throws -> Date {
        let (state, until) = try file.update { state in
            var ends: [Date] = []
            for id in ids {
                let end = try state.open(id, minutes: minutes, intention: intention, now: Date(), calendar: calendar)
                // If iOS can't promise to relock, this throws and everything stays shut.
                try callBack(relockName(id), at: end)
                ends.append(end)
            }
            return (state, ends.min() ?? Date())
        }
        applyShields(state)
        try? armBackup(state)
        if let first = state.openSessions(now: Date()).filter({ ids.contains($0.key) }).min(by: { $0.value < $1.value }) { remind(first.key, at: first.value, state) }
        return until
    }

    static let focus = DeviceActivityName("focus")

    static func startFocus(minutes: Int) throws -> Date {
        let (state, until) = try file.update { state in
            let until = try state.startFocus(minutes: minutes, now: Date())
            // If iOS can't promise to end it, this throws and nothing changes.
            try callBack(focus, at: until)
            return (state, until)
        }
        applyShields(state)
        try? syncMonitoring(state) // drops the relocks of sessions it cut short
        try? armBackup(state)
        dropReminders(state.locks.map(\.id))
        return until
    }

    static func relock(_ id: UUID) throws {
        applyShields(try file.update { $0.relock(id); return $0 })
        DeviceActivityCenter().stopMonitoring([relockName(id)])
        dropReminders([id])
    }

    static func delete(_ id: UUID) throws {
        let state = try file.update { try $0.delete(id, now: Date()); return $0 }
        store(id).clearAllSettings()
        applyShields(state)
        try syncMonitoring(state)
    }

    // MARK: Notifications

    /// Before iOS 26.5 a shield can't open the app, so the user taps this instead.
    static func notifyToStart(_ name: String) {
        let content = UNMutableNotificationContent()
        content.title = "Tap to start"
        content.body = "\(name) opens when you finish the challenge."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "start", content: content, trigger: nil))
    }

    /// A warning a minute before a session ends, and one just after in case the lock didn't shut. iOS shows these on its own,
    /// without waking Holdfast, so they don't depend on Screen Time. Tapping the second opens Holdfast, which locks it.
    private static func remind(_ id: UUID, at end: Date, _ state: AppState) {
        // On a schedule, the session can outlast the lock.
        guard let lock = state.locks.first(where: { $0.id == id }), state.shouldShield(lock, now: end, calendar: calendar) else { return }
        for (kind, title, body, date) in [("soon", "1 minute left", "\(lock.name) locks at \(end.formatted(date: .omitted, time: .shortened)).", end - 60),
                                          ("over", "Time's up", "If \(lock.name) is still open, tap to lock it.", end + 20)] {
            let wait = date.timeIntervalSinceNow
            guard wait > 20 else { continue } // too soon after opening it to be useful
            let content = UNMutableNotificationContent()
            (content.title, content.body, content.sound) = (title, body, .default)
            UNUserNotificationCenter.current().add(UNNotificationRequest(
                identifier: "\(kind).\(id.uuidString)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
        }
    }

    private static func dropReminders(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids.flatMap { ["soon.\($0.uuidString)", "over.\($0.uuidString)"] })
    }

    static func clearNotifications() {
        // Only this one is waiting: daily reminders have to stay.
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["start"])
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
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

func shortTime(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))
}

extension MathLevel {
    var label: String { rawValue.capitalized }
}

extension Challenge {
    /// Completes "To open it, …".
    var phrase: String {
        switch self {
        case .timer(let s): "watch a timer for \(waitText(s))"
        case .math(_, let n): "solve \(n) math problem\(n == 1 ? "" : "s")"
        case .learn(let topic, let n): "learn about \(topic) and answer \(n) question\(n == 1 ? "" : "s")"
        case .ads(let n): "watch \(n) ad\(n == 1 ? "" : "s")"
        case .move(.steps, let n): "walk \(n) steps"
        case .move(.squats, let n): "do \(n) squat\(n == 1 ? "" : "s")"
        case .move(.pushups, let n): "do \(n) push-up\(n == 1 ? "" : "s")"
        }
    }

    var short: String {
        switch self {
        case .timer(let s): "\(waitText(s)) timer"
        case .math(let level, let n): "\(n) \(level.rawValue) math problem\(n == 1 ? "" : "s")"
        case .learn(let topic, let n): "\(n) question\(n == 1 ? "" : "s") on \(topic)"
        case .ads(let n): "\(n) ad\(n == 1 ? "" : "s")"
        case .move(.steps, let n): "\(n) steps"
        case .move(.squats, let n): "\(n) squat\(n == 1 ? "" : "s")"
        case .move(.pushups, let n): "\(n) push-up\(n == 1 ? "" : "s")"
        }
    }
}
