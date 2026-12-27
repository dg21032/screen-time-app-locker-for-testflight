import FamilyControls
import LockCore
import SwiftUI
import UIKit
import UserNotifications

/// A wait on screen. It exists only while someone is watching it.
struct ActiveWait: Identifiable {
    let id = UUID()
    let lockIDs: [UUID]
    let name: String
    let purpose: Purpose
    let link: String?
    let startedAt: Date
    let readyAt: Date
    let maxMinutes: Int
}

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    @Published var state = AppState()
    @Published var authorized = AuthorizationCenter.shared.authorizationStatus == .approved
    @Published var wait: ActiveWait?
    @Published var errorText: String?
    @Published private(set) var alertTitle = ""
    @Published var path: [UUID] = []

    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { alert("Something went wrong", error.localizedDescription) }
        reload()
    }

    private func alert(_ title: String, _ text: String) {
        alertTitle = title
        errorText = text
    }

    private func reload() {
        do { state = try Engine.file.read() } catch { alert("Your locks couldn't be read", error.localizedDescription) }
    }

    /// Also repairs anything a missed background callback left behind.
    func becameActive() {
        #if DEBUG
        if Demo.screen != nil { return }
        #endif
        reload()
        guard authorized else { return }
        Engine.clearNotifications()
        var route: Route?
        attempt {
            // Coming back from Control Center keeps the wait; anything else already ended it.
            let latest = try Engine.file.update { state in
                if self.wait == nil { state.cancelAllWaits(now: Date()) }
                route = state.takeRoute(now: Date())
                return state
            }
            Engine.applyShields(latest)
            try Engine.syncMonitoring(latest)
        }
        if let route { begin(route.lockIDs, purpose: .open, link: route.link) }
    }

    // MARK: Waiting

    func begin(_ ids: [UUID], purpose: Purpose, link: String? = nil) {
        guard wait == nil else { return }
        attempt {
            guard let request = try Engine.startWait(ids, purpose: purpose) else { return }
            let locks = try Engine.file.read().locks.filter { ids.contains($0.id) }
            wait = ActiveWait(lockIDs: ids, name: locks.map(\.name).formatted(), purpose: purpose, link: link,
                              startedAt: request.startedAt, readyAt: request.readyAt, maxMinutes: locks.map(\.maxSessionMinutes).min() ?? 1)
            UIApplication.shared.isIdleTimerDisabled = true
        }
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
        guard wait != nil else { return }
        cancelWait()
        alert("Timer cancelled", "The timer only runs while you watch it. Start again if you still want in.")
    }

    /// Runs the moment the timer ends.
    func finishWait(minutes: Int, intention: String) async {
        guard let wait, Date() >= wait.readyAt else { return }
        endWait()
        guard wait.purpose == .open else {
            attempt { try Engine.file.update { state in for id in wait.lockIDs { try state.beginEdit(id, now: Date()) } } }
            path = Array(wait.lockIDs.prefix(1))
            return
        }
        var until: Date?
        attempt { until = try Engine.open(wait.lockIDs, minutes: minutes, intention: intention.isEmpty ? nil : intention) }
        guard let until else { return }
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
    func save(_ lock: Lock, isNew: Bool) -> Bool {
        var saved = false
        attempt {
            let next = try Engine.file.update {
                if isNew { try $0.add(lock, now: Date()) } else { try $0.update(lock, now: Date()) }
                return $0
            }
            saved = true
            Engine.applyShields(next)
            try Engine.syncMonitoring(next)
        }
        return saved
    }
}
