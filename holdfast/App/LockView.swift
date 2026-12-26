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
                let now = context.date
                List {
                    Section { current(lock, now: now) }
                    Section("Details") {
                        LabeledContent("Rule", value: lock.rule.summary)
                        LabeledContent("Wait", value: waitText(lock.waitSeconds))
                        LabeledContent("Longest session", value: waitText(lock.maxSessionMinutes * 60))
                        if let left = model.state.opensLeft(lock, now: now, calendar: .current) {
                            LabeledContent("Opens left today", value: "\(left)")
                        }
                    }
                    if let s = lock.activitySelection { SelectionSection(selection: s) }
                    editSection(lock, now: now)
                }
            }
            .navigationTitle(lock.name)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $editing) { EditorView(lock: lock) }
            .confirmationDialog("Delete \(lock.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete lock", role: .destructive) { model.attempt { try Engine.delete(id) }; dismiss() }
            }
        }
    }

    @ViewBuilder private func current(_ lock: Lock, now: Date) -> some View {
        switch model.state.status(lock, now: now, calendar: .current) {
        case .off: Text("This lock is turned off.")
        case .idle: Text("Nothing is blocked right now.")
        case .locked:
            if model.state.opensLeft(lock, now: now, calendar: .current) == 0 {
                Text("No opens left today. This lock can open again tomorrow.")
            } else {
                Button("Start the \(waitText(lock.waitSeconds)) wait") {
                    model.attempt { try Engine.startWait(id, purpose: .open) }
                }.font(.headline)
            }
        case .waiting(let r):
            WaitingView(request: r, now: now) { model.attempt { try Engine.cancelWait(id) } }
        case .ready(let r) where r.purpose == .open:
            ReadyView(lock: lock)
        case .ready:
            Button("Start editing") {
                model.attempt { try Engine.file.update { try $0.beginEdit(id, now: Date()) } }
            }.font(.headline)
        case .unlocked(let until):
            LabeledContent("Open for", value: countdown(to: until, now: now)).font(.headline.monospacedDigit())
            Button("Lock it again now") { model.attempt { try Engine.relock(id) } }
        }
    }

    @ViewBuilder private func editSection(_ lock: Lock, now: Date) -> some View {
        Section {
            if model.state.canEdit(id, now: now) {
                Button("Edit lock") { editing = true }
                Button("Delete lock", role: .destructive) { confirmDelete = true }
            } else if model.state.request(id, now: now) == nil {
                Button("Wait to edit or delete") { model.attempt { try Engine.startWait(id, purpose: .edit) } }
            }
        } footer: {
            if let until = model.state.runtime[id]?.editableUntil, until > now {
                Text("You can change this lock for \(countdown(to: until, now: now)).")
            } else {
                Text("Changing a lock takes the same wait as opening it.")
            }
        }
    }
}

/// Inhale and exhale with the circle while the timer runs.
private struct WaitingView: View {
    let request: WaitRequest
    let now: Date
    let walkAway: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inhaling = Int(now.timeIntervalSince(request.startedAt)) / 4 % 2 == 0
        VStack(spacing: 24) {
            ZStack {
                Circle().fill(.tint.opacity(0.2))
                    .scaleEffect(reduceMotion || inhaling ? 1 : 0.6)
                    .animation(.easeInOut(duration: 4), value: inhaling)
                VStack {
                    Text(countdown(to: request.readyAt, now: now)).font(.largeTitle.bold().monospacedDigit())
                    Text(inhaling ? "Breathe in" : "Breathe out").foregroundStyle(.secondary)
                }
            }
            .frame(width: 220, height: 220)
            Text("You can leave. We'll notify you when it's ready.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(request.purpose == .open ? "I don't need it" : "Cancel", action: walkAway)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity).padding(.vertical)
    }
}

private struct ReadyView: View {
    @EnvironmentObject private var model: Model
    let lock: Lock
    @State private var minutes: Int
    @State private var intention = ""

    init(lock: Lock) {
        self.lock = lock
        _minutes = State(initialValue: min(5, lock.maxSessionMinutes))
    }

    var body: some View {
        TextField("What are you opening it for? (optional)", text: $intention)
        Stepper("Open for \(minutes) min", value: $minutes, in: 1...lock.maxSessionMinutes)
        Button("Open \(lock.name)") {
            model.attempt { try Engine.open(lock.id, minutes: minutes, intention: intention.isEmpty ? nil : intention) }
        }.font(.headline)
        Button("I don't need it") { model.attempt { try Engine.cancelWait(lock.id) } }
    }
}

struct SelectionSection: View {
    let selection: FamilyActivitySelection

    var body: some View {
        Section("Locked apps and sites") {
            ForEach(Array(selection.categoryTokens), id: \.self) { Label($0) }
            ForEach(Array(selection.applicationTokens), id: \.self) { Label($0) }
            ForEach(Array(selection.webDomainTokens), id: \.self) { Label($0) }
        }
    }
}
