import FamilyControls
import LockCore
import SwiftUI
import UIKit
import UserNotifications

/// A challenge on screen. It exists only while someone is watching it.
struct ActiveWait: Identifiable {
    let id = UUID()
    let lockIDs: [UUID]
    let name: String
    let purpose: Purpose
    let link: String?
    let startedAt: Date
    let maxMinutes: Int
    let stages: [Challenge]
    var index = 0
    var practice = false
}

/// Keeps Holdfast running for up to half a minute after someone leaves it. iOS closes apps that don't hand it back in time.
@MainActor
private final class ExtraTime {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in self?.end() } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    @Published var state = AppState()
    @Published var authorized = AuthorizationCenter.shared.authorizationStatus == .approved || Engine.isDemo
    @Published var wait: ActiveWait?
    /// The app being opened, for the moment before it comes up.
    @Published var opening: String?
    @Published var errorText: String?
    @Published private(set) var alertTitle = ""
    @Published var path: [UUID] = []
    @Published var tab = AppTab.locks
    @Published var learn = LearnState()
    @Published var learnPath: [LearnRoute] = []
    @Published var notes = NotesLibrary()
    @Published var showsSettings = false

    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { alert("Something went wrong", error.localizedDescription) }
        reload()
    }

    /// For anything that waits for iOS. The screen stays usable, and leaving Holdfast doesn't cut it off halfway.
    @discardableResult
    func ask<T>(_ work: @escaping () throws -> T) async -> T? {
        let time = ExtraTime()
        defer { time.end() }
        do {
            let result = try await Engine.inBackground(work)
            reload()
            return result
        } catch {
            alert("Something went wrong", error.localizedDescription)
            reload()
            return nil
        }
    }

    private func alert(_ title: String, _ text: String) {
        alertTitle = title
        errorText = text
    }

    /// Kept here, because reading it again for every change would be slow.
    private var older: [LogEvent] = []

    private func reload() {
        do { state = try Engine.file.read(); state.older = older } catch { return alert("Your locks couldn't be read", error.localizedDescription) }
        Friends.shared.changed()
    }

    /// Also repairs anything a missed background callback left behind.
    func becameActive() {
        #if DEBUG
        if Demo.screen != nil, !Demo.isLive { return }
        #endif
        // First, because someone who tapped the button on a locked app is waiting for this.
        takeRequest()
        do { older = try Engine.history.collect(from: Engine.file, now: Date()) } catch { alert("Your history couldn't be read", error.localizedDescription) }
        // Only a clear no counts. Right after the app starts, iOS can say it doesn't know yet.
        let accessOff = !Engine.isDemo && AuthorizationCenter.shared.authorizationStatus == .denied
        if authorized || accessOff { try? Engine.file.update { $0.track(accessOff: accessOff, now: Date()) } }
        reload()
        do { learn = try Engine.learning.read(); Reminders.refresh(learn) } catch { alert("Your lessons couldn't be read", error.localizedDescription) }
        do { notes = try Engine.notes.read() } catch { alert("Your notes couldn't be read", error.localizedDescription) }
        Friends.shared.resume()
        guard authorized else { return }
        Engine.clearNotifications()
        Task { await ask { try Engine.repair() } }
    }

    /// Starts the challenge someone asked for on a locked app.
    func takeRequest() {
        guard authorized else { return }
        var route: Route?
        attempt {
            try Engine.file.update { state in
                // Coming back from Control Center keeps the wait; anything else already ended it.
                if self.wait == nil { state.cancelAllWaits(now: Date()) }
                route = state.takeRoute(now: Date())
            }
        }
        guard let route else { return }
        if wait?.practice == true { endWait() }
        begin(route.lockIDs, purpose: .open, link: route.link)
    }

    /// The button can be tapped while Holdfast is already open next to the locked app, and then nothing else says so.
    private init() {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Task { @MainActor in if UIApplication.shared.applicationState != .background { Model.shared.takeRequest() } }
        }, Engine.requested as CFString, nil, .deliverImmediately)
    }

    // MARK: Waiting

    func begin(_ ids: [UUID], purpose: Purpose, link: String? = nil) {
        guard wait == nil else { return }
        if let end = state.focusEnd(now: Date()) {
            return alert("Focus is on", "Everything stays locked until \(end.formatted(date: .omitted, time: .shortened)).")
        }
        attempt {
            let request = try Engine.startWait(ids, purpose: purpose)
            let locks = try Engine.file.read().locks.filter { ids.contains($0.id) }
            wait = ActiveWait(lockIDs: ids, name: locks.map(\.name).formatted(), purpose: purpose, link: link,
                              startedAt: request.startedAt, maxMinutes: locks.map(\.maxSessionMinutes).min() ?? 1,
                              stages: request.stages ?? [])
            showsSettings = false
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    /// Returns when it ends, or nil if it couldn't start.
    @discardableResult
    func startFocus(minutes: Int) async -> Date? {
        if wait != nil { cancelWait() }
        return await ask { try Engine.startFocus(minutes: minutes) }
    }

    /// The same challenge without a lock behind it.
    func practice(_ challenge: Challenge) {
        guard wait == nil, challenge.isValid else { return }
        wait = ActiveWait(lockIDs: [], name: "Practice", purpose: .open, link: nil, startedAt: Date(), maxMinutes: 1,
                          stages: [challenge], practice: true)
        UIApplication.shared.isIdleTimerDisabled = true
    }

    @discardableResult
    func learning<T>(_ change: (inout LearnState) -> T) -> T? {
        do {
            let (state, result) = try Engine.learning.update { s in let r = change(&s); return (s, r) }
            learn = state
            Reminders.refresh(state)
            Friends.shared.changed()
            return result
        } catch {
            alert("Your lessons couldn't be saved", error.localizedDescription)
            return nil
        }
    }

    func addNotes(name: String, text: String) throws -> StudyNotes {
        let (library, material) = try Engine.notes.update { l in let m = try l.add(name: name, text: text, now: Date()); return (l, m) }
        notes = library
        return material
    }

    func changeNotes(_ change: (inout NotesLibrary) -> Void) {
        do { notes = try Engine.notes.update { change(&$0); return $0 } } catch { alert("Your notes couldn't be saved", error.localizedDescription) }
    }

    private func endWait() {
        wait = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func cancelWait() {
        guard let wait else { return }
        endWait()
        attempt { try Engine.file.update { state in wait.lockIDs.forEach { state.cancelWait($0, now: Date()) } } }
    }

    /// Leaving, locking the phone or closing the app ends the wait.
    func leftApp() {
        guard let wait else { return }
        cancelWait()
        if !wait.practice { alert("Challenge cancelled", "Leaving Holdfast cancels it. Start again if you still want in.") }
    }

    /// Runs the moment a challenge is done. The last one opens the lock.
    func finishStage(_ index: Int, of id: UUID, minutes: Int, intention: String) async {
        guard var wait, wait.id == id, wait.index == index else { return } // a double tap must not skip the next one
        if wait.practice {
            endWait()
            // A lesson has already shown its result.
            if case .learn = wait.stages.first { return }
            alert("Well done", "You finished the challenge.")
            return
        }
        var done: Bool?
        attempt { done = try Engine.file.update { try $0.completeStage(wait.lockIDs, now: Date()) } }
        guard let done else { return cancelWait() }
        if !done {
            wait.index += 1
            self.wait = wait
            return
        }
        if wait.purpose == .open { opening = wait.name }
        defer { opening = nil }
        endWait()
        guard wait.purpose == .open else {
            attempt { try Engine.file.update { state in for id in wait.lockIDs { try state.beginEdit(id, now: Date()) } } }
            tab = .locks
            path = Array(wait.lockIDs.prefix(1))
            return
        }
        let ids = wait.lockIDs, start = Date()
        guard let until = await ask({ try Engine.open(ids, minutes: minutes, intention: intention.isEmpty ? nil : intention) }) else { return }
        Task {
            let time = ExtraTime()
            await Engine.makeSure(since: start)
            time.end()
        }
        try? await Task.sleep(for: .milliseconds(400)) // let iOS take the shield down first
        if let url = wait.link.flatMap(URL.init(string:)), await UIApplication.shared.open(url) { return }
        alert("\(wait.name) is open", "Go back to the app. It locks again at \(until.formatted(date: .omitted, time: .shortened)).")
    }

    func authorize() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            authorized = true
            becameActive()
        } catch { alert("Something went wrong", error.localizedDescription) }
    }

    /// Returns false if the lock couldn't be saved.
    func save(_ lock: Lock, isNew: Bool, fewerApps: Bool = false) -> Bool {
        var saved = false
        attempt {
            try Engine.file.update { if isNew { try $0.add(lock, now: Date()) } else { try $0.update(lock, fewerApps: fewerApps, now: Date()) } }
            saved = true
        }
        if saved { Task { await ask { try Engine.settle() } } }
        return saved
    }
}
