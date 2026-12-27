import Foundation
import LockCore
import ManagedSettings
import ManagedSettingsUI
import UIKit

final class ShieldConfigExtension: ShieldConfigurationDataSource {
    override func configuration(shielding application: Application) -> ShieldConfiguration {
        SeenApps.record(application)
        return make(application.localizedDisplayName, application.token.map { [.app($0)] } ?? [])
    }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        SeenApps.record(application)
        return make(application.localizedDisplayName,
             (application.token.map { [.app($0)] } ?? []) + (category.token.map { [.category($0)] } ?? []))
    }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        SeenApps.record(webDomain)
        return make(webDomain.domain, webDomain.token.map { [.web($0)] } ?? [])
    }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        SeenApps.record(webDomain)
        return make(webDomain.domain,
             (webDomain.token.map { [.web($0)] } ?? []) + (category.token.map { [.category($0)] } ?? []))
    }

    private func make(_ name: String?, _ targets: [ShieldTarget]) -> ShieldConfiguration {
        let now = Date(), name = name ?? "This"
        let state = try? Engine.file.read()
        let locks = state?.shielding(targets, now: now) ?? []

        var subtitle = "Open Holdfast to unlock it."
        var action = "Start"
        if let end = state?.focusEnd(now: now) {
            subtitle = "Focus is on until \(end.formatted(date: .omitted, time: .shortened))."
            action = "View in Holdfast"
        } else if let state, let lock = locks.first {
            if locks.contains(where: { state.opensLeft($0, now: now, calendar: Engine.calendar) == 0 }) {
                subtitle = "No opens left today for \(lock.name)."
                action = "View in Holdfast"
            } else {
                subtitle = "To open it, \(Challenge.merged(locks.map(\.challenge)).map(\.phrase).joined(separator: ", then "))."
            }
        }
        let look = Looks.now().palette
        let text = UIColor(hex: look.text), ink = UIColor(hex: look.ink)
        return ShieldConfiguration(
            backgroundBlurStyle: look.isDark ? .systemThickMaterialDark : .systemThickMaterialLight,
            backgroundColor: ink.withAlphaComponent(0.94),
            icon: UIImage(systemName: "lock.fill")?.withTintColor(text, renderingMode: .alwaysOriginal),
            title: .init(text: "\(name) is locked", color: text),
            subtitle: .init(text: subtitle, color: text.withAlphaComponent(0.8)),
            primaryButtonLabel: .init(text: "Not now", color: UIColor(hex: look.onAccent)),
            primaryButtonBackgroundColor: UIColor(hex: look.accent),
            secondaryButtonLabel: .init(text: action, color: text))
    }
}
