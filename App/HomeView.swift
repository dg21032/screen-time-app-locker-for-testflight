import LockCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: Model
    @State private var adding = false
    @State private var showingGoal = false

    var body: some View {
        NavigationStack(path: $model.path) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrollView {
                    VStack(spacing: 16) {
                        if model.state.locks.isEmpty {
                            empty
                        } else {
                            ForEach(model.state.locks) { LockCard(lock: $0, now: context.date) }
                            BigButton(title: "Lock more apps", prominent: false) { adding = true }
                            TodayCard(now: context.date) { showingGoal = true }
                        }
                    }
                    .padding(16)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Holdfast")
            .navigationDestination(for: UUID.self) { LockView(id: $0) }
            .sheet(isPresented: $adding) { EditorView(lock: nil) }
            .sheet(isPresented: $showingGoal) { GoalView().presentationDetents([.medium]) }
        }
    }

    private var empty: some View {
        Card {
            Image(systemName: "lock.open.fill").font(.largeTitle).foregroundStyle(.tint)
            Text("Nothing is locked yet").font(.title2.bold())
            Text("Pick an app you open too often. You'll have to watch a short timer before it opens.")
                .foregroundStyle(.secondary)
            BigButton(title: "Lock an app") { adding = true }
        }
    }
}

private struct LockCard: View {
    @EnvironmentObject private var model: Model
    let lock: Lock
    let now: Date

    var body: some View {
        let status = model.state.status(lock, now: now, calendar: .current)
        Card {
            NavigationLink(value: lock.id) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lock.name).font(.title3.bold())
                        Text(line(status)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.subheadline.bold()).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            AppIcons(selection: lock.activitySelection)
            OpenButton(lock: lock, status: status, now: now)
        }
    }

    private func line(_ status: LockStatus) -> String {
        switch status {
        case .off: "Turned off"
        case .idle: "Not locked right now"
        case .locked, .waiting, .ready: "Locked"
        case .unlocked(let until): "Open for \(countdown(to: until, now: now))"
        }
    }
}

/// The one thing you can do with a lock right now.
struct OpenButton: View {
    @EnvironmentObject private var model: Model
    let lock: Lock
    let status: LockStatus
    let now: Date

    var body: some View {
        switch status {
        case .locked where model.state.opensLeft(lock, now: now, calendar: .current) == 0:
            Text("No opens left today. Try again tomorrow.").font(.subheadline).foregroundStyle(.secondary)
        case .locked:
            BigButton(title: "Open", detail: "\(waitText(lock.waitSeconds)) timer first") {
                model.begin([lock.id], purpose: .open)
            }
        case .unlocked:
            BigButton(title: "Lock it now", prominent: false) { model.attempt { try Engine.relock(lock.id) } }
        case .off, .idle, .waiting, .ready:
            EmptyView()
        }
    }
}

private struct TodayCard: View {
    @EnvironmentObject private var model: Model
    let now: Date
    let editGoal: () -> Void

    var body: some View {
        let state = model.state
        let walked = state.events.filter { $0.kind == .resisted && Calendar.current.isDate($0.date, inSameDayAs: now) }.count
        Card {
            HStack {
                Text("Today").font(.headline)
                Spacer()
                Button("Goal: \(state.dailyGoal) opens", action: editGoal).font(.subheadline)
            }
            HStack(alignment: .top) {
                stat(state.opensToday(now: now, calendar: .current), "opened")
                stat(walked, "walked away")
                stat(state.streak(now: now, calendar: .current), "days on goal")
            }
        }
    }

    private func stat(_ value: Int, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text("\(value)").font(.title.bold().monospacedDigit())
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct GoalView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Daily goal").font(.title2.bold())
            Text("Try to open locked apps no more than this many times a day.").foregroundStyle(.secondary)
            Stepper(value: Binding(
                get: { model.state.dailyGoal },
                set: { goal in model.attempt { try Engine.file.update { $0.dailyGoal = goal } } }), in: 0...100) {
                Text("\(model.state.dailyGoal) opens").font(.title3.bold().monospacedDigit())
            }
            Spacer()
            BigButton(title: "Done") { dismiss() }
        }
        .padding(24)
    }
}
