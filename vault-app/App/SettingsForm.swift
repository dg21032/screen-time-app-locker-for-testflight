import SwiftUI
import VaultCore

struct Draft {
    struct Row: Identifiable {
        var id = UUID()
        var name = ""
        var amount = 10
        var unit = 60
    }
    var rows = [Row()]
    var challenge = Challenge.math

    init(_ vault: Vault?) {
        guard let vault, !vault.services.isEmpty else { return }
        challenge = vault.challenge
        rows = vault.services.map {
            let unit = $0.wait % 3600 == 0 ? 3600 : $0.wait % 60 == 0 ? 60 : 1
            return Row(id: $0.id, name: $0.name, amount: $0.wait / unit, unit: unit)
        }
    }

    var services: [Service] {
        rows.map {
            // Clamped first so a huge number can't overflow.
            Service(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespaces),
                    wait: min(max($0.amount, 0), Vault.maxWait + 1) * $0.unit)
        }
    }
}

struct SettingsSections: View {
    @Binding var draft: Draft

    var body: some View {
        Section {
            ForEach($draft.rows) { $row in
                VStack(alignment: .leading) {
                    TextField("App name", text: $row.name)
                    HStack {
                        TextField("Wait", value: $row.amount, format: .number).keyboardType(.numberPad)
                        Picker("Unit", selection: $row.unit) {
                            Text("seconds").tag(1); Text("minutes").tag(60); Text("hours").tag(3600)
                        }.labelsHidden()
                    }
                }
            }
            .onDelete { if draft.rows.count > $0.count { draft.rows.remove(atOffsets: $0) } }
            Button("Add an app") { draft.rows.append(.init()) }
        } header: { Text("Apps and waits") } footer: {
            Text("iPhone has one Screen Time passcode, so a code earned for one app works on all of them. Keep the waits similar.")
        }
        Section("Before the wait") {
            Picker("Challenge", selection: $draft.challenge) {
                Text("5 math problems").tag(Challenge.math)
                Text("Type a paragraph").tag(Challenge.typing)
                Text("None").tag(Challenge.none)
            }
        }
    }
}

struct EditView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft

    var body: some View {
        NavigationStack {
            Form { SettingsSections(draft: $draft) }
                .navigationTitle("Apps and waits")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let saved = model.change {
                                try $0.configure(services: draft.services, challenge: draft.challenge, now: Date())
                            }
                            if saved != nil { model.clearNotification() }
                            dismiss()
                        }.disabled(!Vault.valid(draft.services))
                    }
                }
        }
    }
}
