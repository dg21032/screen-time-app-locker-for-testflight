import SwiftUI
import VaultCore

struct SetupView: View {
    @EnvironmentObject private var model: Model
    @State private var draft = Draft(nil)
    @State private var job: CodeJob?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Screen Time blocks your apps. This vault makes up the passcode, keeps it, and makes you earn it.")
                }
                SettingsSections(draft: $draft)
                Section {
                    Button("Open Screen Time settings") { Task { await model.openScreenTime() } }
                    Text("1. Tap App Limits, add a limit for each app, and turn on Block at End of Limit.")
                    Text("2. Go back and tap Lock Screen Time Settings. It may be inside Passcode & Management.")
                    Text("3. Leave the empty passcode screen open and come back here.")
                } header: { Text("On your iPhone") } footer: {
                    Text("If iPhone offers passcode recovery with your Apple Account, set it up. It's your way back in if you lose this vault. Don't put a limit on this app.")
                }
                Section {
                    Button("Make my passcode") {
                        let code = model.change { vault -> String in
                            try vault.configure(services: draft.services, challenge: draft.challenge, now: Date())
                            return try vault.beginNewCode(now: Date())
                        }
                        if let code { job = .setCode(code, current: nil) }
                    }.disabled(!Vault.valid(draft.services))
                }
            }
            .navigationTitle("Set up your vault")
            .sheet(item: $job) { CodeView(job: $0) }
            .onAppear { draft = Draft(model.vault) }
        }
    }
}
