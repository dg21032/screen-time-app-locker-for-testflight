import FamilyControls
import LockCore
import ManagedSettings
import SwiftUI

private extension Lock {
    var isTimer: Bool { if case .timer = challenge { true } else { false } }
}

struct LockView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        if let lock = model.state.locks.first(where: { $0.id == id }) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let now = context.date, status = model.state.status(lock, now: now, calendar: .current)
                ScrollView {
                    VStack(spacing: 16) {
                        Card {
                            row("Locked", lock.enabled ? lock.rule.summary : "Turned off")
                            row("To open", lock.challenge.short)
                            row("Opens for", "Up to \(waitText(lock.maxSessionMinutes * 60))")
                            row("Opens left today", "\(model.state.opensLeft(lock, now: now, calendar: .current)) of \(lock.opensPerDay)")
                            OpenButton(lock: lock, status: status, now: now)
                        }
                        if let s = lock.activitySelection { apps(s) }
                        change(lock, now: now)
                    }
                    .padding(16)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(lock.name)
            .sheet(isPresented: $editing) { EditorView(lock: lock) }
            .confirmationDialog("Delete \(lock.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete lock", role: .destructive) { model.attempt { try Engine.delete(id) }; dismiss() }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing)
        }
    }

    private func apps(_ s: FamilyActivitySelection) -> some View {
        Card {
            Text("What's locked").font(.headline)
            ForEach(Array(s.categoryTokens), id: \.self) { Label($0) }
            ForEach(Array(s.applicationTokens), id: \.self) { Label($0) }
            ForEach(Array(s.webDomainTokens), id: \.self) { Label($0) }
        }
    }

    @ViewBuilder private func change(_ lock: Lock, now: Date) -> some View {
        Card {
            if let until = model.state.runtime[id]?.editableUntil, until > now {
                Text("You can change this lock for \(countdown(to: until, now: now))").font(.headline.monospacedDigit())
                BigButton(title: "Edit") { editing = true }
                Button("Delete lock", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity, minHeight: 44)
            } else {
                Text("Want to change or delete it?").font(.headline)
                Text("You'll go through \(waitText(lock.waitSeconds)) of waiting\(lock.isTimer ? "" : " and the lock's challenge") first, then you can save one change.")
                    .font(.subheadline).foregroundStyle(.secondary)
                BigButton(title: "Change this lock", prominent: false) { model.begin([id], purpose: .edit) }
            }
        }
    }
}
