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
        let locks = (try? Engine.file.read())?.shielding([target]) ?? []
        guard action == .secondaryButtonPressed else { return .close }
        // The wait only runs while it's being watched, so the app starts it, not the shield.
        let route = Route(lockIDs: locks.map(\.id), link: SeenApps.link(for: target), at: Date())
        try? Engine.file.update { $0.route = route }
        if #available(iOS 26.5, *) { return .openParentalControlsApp }
        Engine.notifyToStart(locks.first?.name ?? "This")
        return .defer
    }
}
