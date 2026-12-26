import FamilyControls
import SwiftUI
import UserNotifications

@main
struct HoldfastApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = Model.shared
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.authorized { HomeView() } else { WelcomeView() }
            }
            .environmentObject(model)
            .tint(.accentColor)
            .alert("Something went wrong", isPresented: Binding(
                get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorText ?? "") }
            .onChange(of: phase, initial: true) { if phase == .active { model.becameActive() } }
            .onReceive(AuthorizationCenter.shared.$authorizationStatus) { status in
                let approved = status == .approved
                guard approved != model.authorized else { return }
                model.authorized = approved
                if approved { model.becameActive() }
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["lock"] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run { Model.shared.show(id) }
    }
}
