import Foundation
import LockCore
import ManagedSettings

final class ShieldActionHandler: ShieldActionDelegate {
    override func handle(action: ShieldAction, for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(respond(to: action, .app(application)))
    }
    override func handle(action: ShieldAction, for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(respond(to: action, .web(webDomain)))
    }
    override func handle(action: ShieldAction, for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        completionHandler(respond(to: action, .category(category)))
    }

    private func respond(to action: ShieldAction, _ target: ShieldTarget) -> ShieldActionResponse {
        let state = try? Engine.file.read()
        let locks = state?.shielding([target]) ?? []
        guard action == .secondaryButtonPressed else {
            for lock in locks where state?.request(lock.id, now: Date())?.purpose == .open {
                try? Engine.cancelWait(lock.id)
            }
            return .close
        }
        // Several locks can cover one app; all of their waits run side by side.
        // Repeat taps keep the running wait and just re-arm its notification.
        for lock in locks { try? Engine.startWait(lock.id, purpose: .open) }
        try? Engine.file.update { $0.routeLockID = locks.first?.id }
        if #available(iOS 26.5, *) { return .openParentalControlsApp }
        return .defer // redraws the shield, now showing when the wait ends
    }
}
