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
        if let state, let lock = locks.first {
            if locks.contains(where: { state.opensLeft($0, now: now, calendar: Engine.calendar) == 0 }) {
                subtitle = "No opens left today for \(lock.name)."
                action = "View in Holdfast"
            } else {
                subtitle = "To open it, \(Challenge.merged(locks.map(\.challenge)).map(\.phrase).joined(separator: ", then "))."
            }
        }
        let paper = UIColor(red: 0.95, green: 0.95, blue: 0.90, alpha: 1)
        return ShieldConfiguration(
            backgroundBlurStyle: .systemThickMaterialDark,
            backgroundColor: UIColor(red: 0.07, green: 0.20, blue: 0.19, alpha: 0.9),
            icon: UIImage(systemName: "lock.fill")?.withTintColor(paper, renderingMode: .alwaysOriginal),
            title: .init(text: "\(name) is locked", color: paper),
            subtitle: .init(text: subtitle, color: paper.withAlphaComponent(0.8)),
            primaryButtonLabel: .init(text: "Not now", color: UIColor(red: 0.07, green: 0.20, blue: 0.19, alpha: 1)),
            primaryButtonBackgroundColor: UIColor(red: 0.96, green: 0.74, blue: 0.36, alpha: 1),
            secondaryButtonLabel: .init(text: action, color: paper))
    }
}
