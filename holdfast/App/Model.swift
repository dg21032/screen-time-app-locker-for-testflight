import FamilyControls
import LockCore
import SwiftUI
import UserNotifications

@MainActor
final class Model: ObservableObject {
    static let shared = Model()

    @Published var state = AppState()
    @Published var authorized = AuthorizationCenter.shared.authorizationStatus == .approved
    @Published var errorText: String?
    @Published var path: [UUID] = []

    func attempt(_ action: () throws -> Void) {
        do { try action() } catch { errorText = error.localizedDescription }
        reload()
    }

    private func reload() {
        do { state = try Engine.file.read() } catch { errorText = "Your locks couldn't be read: \(error.localizedDescription)" }
    }

    /// Also repairs anything a missed background callback left behind.
    func becameActive() {
        reload()
        guard authorized else { return }
        attempt {
            let latest = try Engine.file.read()
            Engine.applyShields(latest)
            try Engine.syncMonitoring(latest)
        }
        if let id = state.routeLockID {
            attempt { try Engine.file.update { $0.routeLockID = nil } }
            show(id)
        }
    }

    func show(_ id: UUID) {
        reload()
        if state.locks.contains(where: { $0.id == id }) { path = [id] }
    }

    func authorize() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            authorized = true
            becameActive()
        } catch { errorText = error.localizedDescription }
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
