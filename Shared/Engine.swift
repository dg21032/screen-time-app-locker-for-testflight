import DeviceActivity
import FamilyControls
import Foundation
import LockCore
import ManagedSettings
import os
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
    /// App only, like the lessons.
    static let history = History(directory: directory)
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

    /// Puts right anything a missed background callback left behind.
    static func repair() throws {
        if let result = try? sessions.check(now: Date()) { shut(result, "Opening Holdfast") }
        try settle()
    }

    /// Makes iOS match the saved state. Never while holding the file, so a background callback may change it in between.
    /// Then it goes again, or this could take down a shield that was only just put up.
    static func settle() throws {
        var state = try file.read()
        for _ in 0..<3 {
            applyShields(state)
            let now = Date(), next = try file.read(), before = state
            state = next
            let shutNow: [Bool] = next.locks.map { next.shouldShield($0, now: now, calendar: calendar) }
            let shutThen: [Bool] = before.locks.map { before.shouldShield($0, now: now, calendar: calendar) }
            if next.locks == before.locks, shutNow == shutThen { break }
        }
        try syncMonitoring(state)
    }

    private static let queue = DispatchQueue(label: "locks", qos: .userInitiated)

    /// Everything in the app that asks iOS for something goes through here, one at a time. iOS can take seconds to answer,
    /// and on the main thread that freezes the screen until iOS closes the app.
    static func inBackground<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result(catching: work)) } }
    }

    // MARK: Requests from a locked app

    static let requested = appGroup + ".requested"

    static func request(_ route: Route) {
        _ = try? file.update { $0.route = route }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), .init(requested as CFString), nil, nil, true)
    }

    // MARK: Monitoring

    static let daily = DeviceActivityName("daily")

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

        try sessions.sync(state, now: Date())
    }

    /// iOS's side of `Sessions`, which decides which alarms there are.
    private struct Schedules: AlarmCenter {
        var running: Set<String> { isDemo ? [] : Set(DeviceActivityCenter().activities.map(\.rawValue)) }
        func stop(_ names: [String]) {
            if !isDemo { DeviceActivityCenter().stopMonitoring(names.map { DeviceActivityName($0) }) }
        }
        func start(_ alarm: Alarm) throws {
            if isDemo { return }
            var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
            for use in alarm.uses {
                guard let s = use.lock.activitySelection else { continue }
                for m in use.minutes {
                    events[.init("\(use.lock.id.uuidString).\(m)")] = DeviceActivityEvent(
                        applications: s.applicationTokens, categories: s.categoryTokens, webDomains: s.webDomainTokens,
                        threshold: DateComponents(hour: m / 60, minute: m % 60))
                }
            }
            let schedule = DeviceActivitySchedule(intervalStart: Alarm.parts(alarm.start, calendar), intervalEnd: Alarm.parts(alarm.end, calendar),
                                                  repeats: true, warningTime: DateComponents(minute: alarm.warning))
            do { try DeviceActivityCenter().startMonitoring(.init(alarm.name), during: schedule, events: events) } catch {
                trace("\(alarm.name.prefix(6)) refused: \(error)")
                throw error
            }
            let next = schedule.nextInterval.map { "\(clock($0.start)) to \(clock($0.end))" } ?? "never"
            trace("Set \(alarm.name.prefix(6)), iOS says \(next)")
        }
    }
    private static var sessions: Sessions { Sessions(file: file, center: Schedules(), calendar: calendar) }

    /// Every callback from iOS. Which one it was only matters for the testers' log.
    static func alarm(_ name: DeviceActivityName, _ event: AlarmEvent) {
        shared?.set(Date(), forKey: heardKey)
        // First, so it's there even if iOS stops Holdfast right after. Without "Done", it did.
        trace("Woken by \(name.rawValue.prefix(6)) \(event), \(os_proc_available_memory() / 1024) KB left")
        let result: (state: AppState, shut: [UUID: Date])
        do { result = try sessions.alarm(name.rawValue, event, now: Date()) } catch {
            // The saved state can't be changed right now, but reading it is enough to lock whatever is over.
            try? applyShields()
            return trace("Locked without saving: \(error)")
        }
        shut(result, name.rawValue == Sessions.backup ? "Backup (\(event))" : event == .started ? "On time" : "Later try (\(event))")
        trace("Done, \(os_proc_available_memory() / 1024) KB left")
    }

    private static func shut(_ result: (state: AppState, shut: [UUID: Date]), _ source: String) {
        applyShields(result.state)
        dropReminders(Array(result.shut.keys))
        let now = Date()
        if let first = result.shut.values.min() { note("\(source), \(Int(now.timeIntervalSince(first)))s after the end", now) }
    }

    /// The backup is already running when it's set, so iOS should wake the background part within moments. If it doesn't, the
    /// alarm got lost, and then it's set again while Holdfast is still allowed to run. No answer after that ends up in the log.
    static func makeSure(since start: Date) async {
        if isDemo { return }
        for seconds in [2.0, 3, 5, 8] {
            try? await Task.sleep(for: .seconds(seconds))
            if let heard = shared?.object(forKey: heardKey) as? Date, heard >= start { return trace("iOS answered") }
            trace("No answer from iOS, setting it again")
            guard (try? await inBackground { try sessions.tryAgain(now: Date()) }) == true else { return }
        }
    }

    // MARK: Testers' log

    private static let heardKey = "heard"
    private static let notesKey = "relocks", tracesKey = "traces"
    private static var shared: UserDefaults? { UserDefaults(suiteName: appGroup) }
    /// When the last few sessions really ended. No app names, and it never leaves the phone.
    static var relocks: [String] { shared?.stringArray(forKey: notesKey) ?? [] }
    /// What was asked of iOS and every time it woke Holdfast. Kept apart from the state, so it's written even if that can't be read.
    static var traces: [String] { shared?.stringArray(forKey: tracesKey) ?? [] }
    private static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .standard) }
    private static func note(_ text: String, _ now: Date) {
        shared?.set(Array(([clock(now) + ": " + text] + relocks).prefix(8)), forKey: notesKey)
    }
    static func trace(_ text: String) {
        shared?.set(Array(([clock(Date()) + ": " + text] + traces).prefix(24)), forKey: tracesKey)
    }

    // MARK: Actions

    /// Several locks can cover one app, so they wait and open together, or not at all.
    static func startWait(_ ids: [UUID], purpose: Purpose) throws -> WaitRequest {
        try file.update { try $0.startWaits(ids, purpose: purpose, now: Date(), calendar: calendar) }
    }

    static func open(_ ids: [UUID], minutes: Int, intention: String?) throws -> Date {
        let state = try sessions.open(ids, minutes: minutes, intention: intention, now: Date())
        applyShields(state)
        guard let first = state.openSessions(now: Date()).filter({ ids.contains($0.key) }).min(by: { $0.value < $1.value }) else { return Date() }
        remind(first.key, at: first.value, state)
        return first.value
    }

    static func startFocus(minutes: Int) throws -> Date {
        let state = try sessions.startFocus(minutes: minutes, now: Date())
        applyShields(state)
        dropReminders(state.locks.map(\.id))
        return state.focusEnd(now: Date()) ?? Date()
    }

    static func relock(_ id: UUID) throws {
        applyShields(try sessions.relock(id))
        dropReminders([id])
    }

    static func delete(_ id: UUID) throws {
        let state = try file.update { try $0.delete(id, now: Date()); return $0 }
        store(id).clearAllSettings()
        applyShields(state)
        try syncMonitoring(state)
        dropReminders([id])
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
