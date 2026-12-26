import SwiftUI
import VaultCore

struct HomeView: View {
    @EnvironmentObject private var model: Model
    let vault: Vault
    @State private var asking: Ask?
    @State private var job: CodeJob?
    @State private var editing = false

    struct Ask: Identifiable {
        let id = UUID()
        let service: Service?
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                List {
                    if let request = vault.request(now: context.date) {
                        waiting(request, now: context.date)
                    } else {
                        locked
                    }
                }
            }
            .navigationTitle("Vault")
        }
        .sheet(item: $asking) { ChallengeView(challenge: vault.challenge, service: $0.service) }
        .sheet(item: $job) { CodeView(job: $0) }
        .sheet(isPresented: $editing) { EditView(draft: Draft(vault)) }
    }

    @ViewBuilder private var locked: some View {
        Section("Locked apps") {
            ForEach(vault.services) { service in
                HStack {
                    VStack(alignment: .leading) {
                        Text(service.name).font(.headline)
                        Text("\(waitText(service.wait)) wait").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Unlock") { ask(service) }.buttonStyle(.borderedProminent)
                }
            }
        }
        Section {
            LabeledContent("Opened", value: "\(vault.opens)")
            LabeledContent("Walked away", value: "\(vault.skips)")
        }
        Section {
            Button("Change waits or passcode") { ask(nil) }
        } footer: {
            Text(vault.usesOfCode >= 10
                 ? "You've typed this passcode \(vault.usesOfCode) times. Change it before you learn it."
                 : "Changes take your longest wait, \(waitText(vault.longestWait)).")
        }
    }

    @ViewBuilder private func waiting(_ request: Request, now: Date) -> some View {
        let ready = now >= request.ready
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(request.service.map { "Opening \($0)" } ?? "Changing the vault").font(.headline)
                Text(timerInterval: now...max(now, ready ? request.expires : request.ready), countsDown: true)
                    .font(.system(size: 64, weight: .bold)).monospacedDigit()
                Text(ready ? "Your wait is over. Use it before this runs out."
                           : "You can close the app. You'll get a notification when it's ready.")
                    .foregroundStyle(.secondary)
            }.padding(.vertical, 8)
        }
        Section {
            if ready, request.service != nil {
                Button("Give me the code") { unlock(0) }
                if vault.pending != nil || !vault.previous.isEmpty {
                    Menu("The code didn't work") {
                        ForEach(1..<((try? vault.codes(now: now).count) ?? 1), id: \.self) { i in
                            Button("Try saved code \(i + 1)") { unlock(i) }
                        }
                    }
                }
            } else if ready {
                Button("Change apps and waits") { editing = true }
                Button("Set a new passcode") {
                    guard let current = vault.code,
                          let new = model.change({ try $0.beginNewCode(now: Date()) }) else { return }
                    job = .setCode(new, current: current)
                }
            }
            Button(request.service == nil ? "Cancel" : "I don't need it") { model.cancelWait() }
        }
    }

    private func ask(_ service: Service?) {
        if vault.challenge == .none { model.startWait(for: service) } else { asking = Ask(service: service) }
    }

    private func unlock(_ index: Int) {
        guard let codes = model.change({ try $0.codes(now: Date()) }), codes.indices.contains(index) else { return }
        job = .unlock(codes[index])
    }
}
