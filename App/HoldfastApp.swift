import FamilyControls
import SwiftUI

@main
struct HoldfastApp: App {
    @StateObject private var model = Model.shared
    @Environment(\.scenePhase) private var phase

    init() {
        Theme.apply()
        #if DEBUG
        Demo.prepare()
        #endif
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
            .environmentObject(model)
            .foregroundStyle(Theme.text)
            .tint(Theme.text)
            .alert(model.alertTitle, isPresented: Binding(
                get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorText ?? "") }
            .onChange(of: phase, initial: true) {
                if phase == .active { model.becameActive() }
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
        } else {
            RootTabs()
        }
    }
}
