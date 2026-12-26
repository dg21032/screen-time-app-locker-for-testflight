import SwiftUI
import VaultCore

@main
struct VaultApp: App {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if let vault = model.vault {
                    if vault.isSetUp { HomeView(vault: vault) } else { SetupView() }
                } else {
                    ContentUnavailableView {
                        Label("The vault couldn't open", systemImage: "lock.trianglebadge.exclamationmark")
                    } description: { Text("Unlock your iPhone, then try again. Nothing has been deleted.") }
                    actions: { Button("Try again") { model.load() } }
                }
            }
            .environmentObject(model)
            .alert("Something went wrong", isPresented: Binding(
                get: { model.error != nil }, set: { if !$0 { model.error = nil } })) { Button("OK") {} }
                message: { Text(model.error ?? "") }
            .onChange(of: phase) { if phase == .active, model.vault == nil { model.load() } }
        }
    }
}

func waitText(_ seconds: Int) -> String {
    Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide))
}
