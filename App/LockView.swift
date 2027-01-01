import FamilyControls
import LockCore
import ManagedSettings
import SwiftUI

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
                let left = model.state.opensLeft(lock, now: now, calendar: .current)
                PageBody {
                    if case .unlocked(let until) = status {
                        Card("Open for") {
                            Text(countdown(to: until, now: now)).font(.system(size: 64, weight: .medium)).tracking(-2).monospacedDigit()
                                .foregroundStyle(Theme.signal)
                        }
                    }
                    Card {
                        SpecRow(title: "Locked", value: lock.enabled ? lock.rule.summary : "Turned off")
                        SpecRow(title: "To open", value: lock.challenge.short)
                        SpecRow(title: "Opens for", value: "Up to \(waitText(lock.maxSessionMinutes * 60))")
                        SpecRow(title: "Opens left today", value: "\(left) of \(lock.opensPerDay)")
                        Pips(filled: left, total: lock.opensPerDay)
                        OpenButton(lock: lock, status: status, now: now)
                    }
                    if let s = lock.activitySelection { apps(s) }
                    change(lock, now: now)
                }
            }
            .background(Theme.ink)
            .navigationTitle(lock.name)
            .sheet(isPresented: $editing) { EditorView(lock: lock) }
            .confirmationDialog("Delete \(lock.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete lock", role: .destructive) { Task { await model.ask { try Engine.delete(id) } }; dismiss() }
            } message: {
                let run = model.state.onTrack
                if lock.enabled, run > 0 { Text("This ends your run of \(dayCount(run)) on track.") }
            }
        }
    }

    private func apps(_ s: FamilyActivitySelection) -> some View {
        Card("What's locked") {
            ForEach(Array(s.categoryTokens), id: \.self) { Label($0) }
            ForEach(Array(s.applicationTokens), id: \.self) { Label($0) }
            ForEach(Array(s.webDomainTokens), id: \.self) { Label($0) }
        }
    }

    @ViewBuilder private func change(_ lock: Lock, now: Date) -> some View {
        Card {
            if let until = model.state.runtime[id]?.editableUntil, until > now {
                Text("You can change this lock for \(countdown(to: until, now: now))").fontWeight(.medium).monospacedDigit().foregroundStyle(Theme.signal)
                BigButton(title: "Edit", icon: "slider.horizontal.3") { editing = true }
                Button("Delete lock", role: .destructive) { confirmDelete = true }.foregroundStyle(Theme.danger).frame(minHeight: 44)
            } else if model.state.focusEnd(now: now) != nil {
                Text("You can change or delete it after focus.").foregroundStyle(Theme.dim)
            } else {
                Text("Change or delete it").fontWeight(.medium)
                Text("Wait \(waitText(lock.challenge.editWait)) first, then you can save one change.")
                    .font(.subheadline).foregroundStyle(Theme.dim)
                BigButton(title: "Change this lock", prominent: false) { model.begin([id], purpose: .edit) }
            }
        }
    }
}
