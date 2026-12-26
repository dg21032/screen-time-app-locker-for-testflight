import SwiftUI
import UIKit
import UserNotifications
import VaultCore

/// Keychain storage: encrypted by iOS and separate from the app's files.
enum Keychain {
    struct Failure: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "The vault couldn't be read or saved (error \(status))." }
    }
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "vault", kSecAttrAccount as String: "state",
    ]

    /// nil only when nothing was ever saved; any other problem throws.
    static func read() throws -> Data? {
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure(status: status) }
        return out as? Data
    }

    static func write(_ data: Data) throws {
        let value = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }
}

@MainActor
final class Model: ObservableObject {
    @Published private(set) var vault: Vault?
    @Published var error: String?

    init() { load() }

    func load() {
        do {
            vault = try Keychain.read().map { try JSONDecoder().decode(Vault.self, from: $0) } ?? Vault()
        } catch { self.error = error.localizedDescription }
    }

    /// Changes only count once they are safely stored.
    @discardableResult
    func change<T>(_ body: (inout Vault) throws -> T) -> T? {
        guard var next = vault else { return nil }
        do {
            let result = try body(&next)
            try Keychain.write(JSONEncoder().encode(next))
            vault = next
            return result
        } catch VaultError.notReady {
            error = "That wait ran out. Start it again."
        } catch VaultError.invalidSettings {
            error = "Give every app a name and a wait of up to 7 days."
        } catch { self.error = error.localizedDescription }
        return nil
    }

    func startWait(for service: Service?) {
        guard change({ $0.startWait(for: service, now: Date()) }) != nil, let request = vault?.storedRequest else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            let content = UNMutableNotificationContent()
            content.title = "Your wait is over"
            content.body = "You have 10 minutes to use it. You can still walk away."
            content.sound = .default
            try? await center.add(UNNotificationRequest(identifier: "wait", content: content, trigger:
                UNTimeIntervalNotificationTrigger(timeInterval: max(1, request.ready.timeIntervalSinceNow), repeats: false)))
        }
    }

    func cancelWait() {
        change { $0.cancel(now: Date()) }
        clearNotification()
    }

    func clearNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["wait"])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["wait"])
    }

    /// Undocumented links, tried in turn. iOS may refuse them or stop at the main Settings page.
    func openScreenTime() async {
        for link in ["App-prefs:SCREEN_TIME", "App-prefs:root=SCREEN_TIME", "prefs:root=SCREEN_TIME"] {
            if let url = URL(string: link), await UIApplication.shared.open(url) { return }
        }
        error = "iOS didn't allow the link. Open Settings yourself, then tap Screen Time."
    }
}
