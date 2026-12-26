import LockCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: Model
    @State private var adding = false

    var body: some View {
        NavigationStack(path: $model.path) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                List {
                    Section { TodayView(state: model.state, now: context.date) }
                    Section("Locks") {
                        ForEach(model.state.locks) { lock in
                            NavigationLink(value: lock.id) {
                                LockRow(lock: lock, status: model.state.status(lock, now: context.date, calendar: .current),
                                        now: context.date)
                            }
                        }
                        Button { adding = true } label: { Label("Add a lock", systemImage: "plus") }
                    }
                    Section {
                        Stepper("Daily goal: \(model.state.dailyGoal) opens", value: Binding(
                            get: { model.state.dailyGoal },
                            set: { goal in model.attempt { try Engine.file.update { $0.dailyGoal = goal } } }), in: 0...100)
                    } footer: { Text("Your streak counts days in a row at or under this goal.") }
                }
            }
            .navigationTitle("Holdfast")
            .navigationDestination(for: UUID.self) { LockView(id: $0) }
            .sheet(isPresented: $adding) { EditorView(lock: nil) }
        }
    }
}

private struct TodayView: View {
    let state: AppState
    let now: Date

    var body: some View {
        let today = state.events.filter { Calendar.current.isDate($0.date, inSameDayAs: now) }
        HStack {
            stat("\(state.opensToday(now: now, calendar: .current))", "opens today")
            stat("\(today.filter { $0.kind == .resisted }.count)", "walked away")
            stat("\(state.streak(now: now, calendar: .current))", "day streak")
        }
        .padding(.vertical, 6)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title.bold().monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct LockRow: View {
    let lock: Lock
    let status: LockStatus
    let now: Date

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(.tint).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(lock.name).font(.headline)
                Text(detail).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    private var icon: String {
        switch status {
        case .unlocked, .idle, .off: "lock.open"
        case .waiting: "hourglass"
        case .ready: "checkmark.circle.fill"
        case .locked: "lock.fill"
        }
    }

    private var detail: String {
        switch status {
        case .off: "Turned off"
        case .idle: "\(lock.rule.summary), not blocking now"
        case .locked: "Locked, \(waitText(lock.waitSeconds)) wait"
        case .waiting(let r): "Ready in \(countdown(to: r.readyAt, now: now))"
        case .ready(let r): r.purpose == .open ? "Ready to open" : "Ready to edit"
        case .unlocked(let until): "Open for \(countdown(to: until, now: now))"
        }
    }
}

func countdown(to date: Date, now: Date) -> String {
    let left = Int(max(0, date.timeIntervalSince(now)).rounded(.up))
    return Duration.seconds(left).formatted(.time(pattern: left >= 3600 ? .hourMinuteSecond : .minuteSecond))
}

extension Rule {
    var summary: String {
        switch self {
        case .always: return "Always locked"
        case .dailyLimit(let m): return "Locks after \(waitText(m * 60)) a day"
        case .schedule(let w): return "Locks \(clock(w.startMinute)) to \(clock(w.endMinute))"
        }
    }
    private func clock(_ minute: Int) -> String {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
            .formatted(date: .omitted, time: .shortened)
    }
}
