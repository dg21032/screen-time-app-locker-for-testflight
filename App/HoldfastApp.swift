import FamilyControls
import SwiftUI

@main
struct HoldfastApp: App {
    @StateObject private var model = Model.shared
    @StateObject private var settings = AppSettings.shared
    @Environment(\.scenePhase) private var phase

    init() {
        #if DEBUG
        Demo.prepare()
        #endif
        Theme.apply()
        Store.shared.start()
        if Store.shared.canSwitch { Troubles.shared.start() }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let screen = Demo.screen, !Demo.isLive { DemoView(screen: screen) } else { root }
                #else
                root
                #endif
            }
            .id(settings.shown)
            .environmentObject(model)
            .foregroundStyle(Theme.text)
            .tint(Theme.text)
            .preferredColorScheme(settings.shown.palette.isDark ? .dark : .light)
            // Outside the id, so picking a look recolours this sheet without closing it.
            .sheet(isPresented: $model.showsSettings) {
                SettingsView().id(settings.shown).environmentObject(model).foregroundStyle(Theme.text).tint(Theme.text)
            }
            .alert(model.alertTitle, isPresented: Binding(
                get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorText ?? "") }
            .onChange(of: phase, initial: true) { old, _ in
                // While the app is still sliding in, so the challenge is what appears.
                if phase == .inactive, old != .active { model.takeRequest() }
                if phase == .active { model.becameActive(); Task { await Store.shared.refresh() }; settings.followTheDay(); settings.dressWindows() }
                if phase == .background { model.leftApp() }
            }
            .onReceive(AuthorizationCenter.shared.$authorizationStatus) { status in
                let approved = status == .approved
                guard approved != model.authorized, !Engine.isDemo else { return }
                model.authorized = approved
                if approved { model.becameActive() }
            }
        }
    }

    @ViewBuilder private var root: some View {
        if !model.authorized {
            WelcomeView()
        } else if let wait = model.wait {
            ChallengeView(wait: wait).id(wait.id)
        } else if let name = model.opening {
            OpeningView(name: name)
        } else {
            RootTabs()
        }
    }
}
