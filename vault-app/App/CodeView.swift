import SwiftUI
import VaultCore

enum CodeJob: Identifiable {
    case unlock(String)
    case setCode(String, current: String?)

    var id: String { if case .unlock = self { "unlock" } else { "set" } }

    var parts: [CodePart] {
        switch self {
        case .unlock(let code): [CodePart(code: code, intro: "Type these keys.")]
        case .setCode(let new, let current):
            (current.map { [CodePart(code: $0, intro: "First, your current passcode.")] } ?? [])
                + [CodePart(code: new, intro: "Now the new passcode."),
                   CodePart(code: new, intro: "Now the new passcode again.")]
        }
    }
}

struct CodeView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speaker = KeySpeaker()
    @AppStorage("pause") private var pause = 2.0
    let job: CodeJob

    private var isUnlock: Bool { if case .unlock = job { true } else { false } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(isUnlock
                         ? "Tap start, open the blocked app, and ask for more time. Type each key as you hear it."
                         : "Tap start, then go to the passcode screen in Screen Time settings. Type each key as you hear it.")
                    Text("Some digits are decoys, so press delete whenever you hear it.").foregroundStyle(.secondary)
                }
                Section {
                    if speaker.speaking {
                        Label("Reading the keys aloud", systemImage: "speaker.wave.2.fill")
                        Button("Stop", role: .destructive) { speaker.stop() }
                    } else {
                        Button(speaker.finished ? "Read them again" : "Start reading the keys") {
                            do { try speaker.start(job.parts, pause: pause) } catch { model.error = error.localizedDescription }
                        }
                    }
                    if !isUnlock { Button("Open Screen Time settings") { Task { await model.openScreenTime() } } }
                    Stepper("\(pause.formatted()) seconds between keys", value: $pause, in: 1...5, step: 0.5)
                } footer: { Text("Turn your volume up, or use headphones if people are nearby.") }
                Section {
                    Button(isUnlock ? "It worked, lock the vault" : "My iPhone accepted it, lock the vault") {
                        let saved = model.change { if isUnlock { $0.finishUnlock() } else { $0.confirmNewCode() } }
                        if saved != nil { model.clearNotification(); dismiss() }
                    }.disabled(!speaker.finished)
                }
            }
            .navigationTitle(isUnlock ? "Your code" : "Set the passcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .interactiveDismissDisabled()
            .onDisappear { speaker.stop() }
        }
    }
}
