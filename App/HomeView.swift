import LockCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: Model
    @State private var adding = false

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
                        }
                    }
                    .padding(16)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Holdfast")
            .navigationDestination(for: UUID.self) { LockView(id: $0) }
            .sheet(isPresented: $adding) { EditorView(lock: nil) }
        }
    }

    private var empty: some View {
        Card {
            Image(systemName: "lock.open.fill").font(.largeTitle).foregroundStyle(.tint)
            Text("Nothing is locked yet").font(.title2.bold())
            Text("Pick an app you open too often. You'll have to finish a challenge before it opens: a timer, math, a lesson or exercise.")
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
        case .locked, .waiting, .ready: "Locked, \(model.state.opensLeft(lock, now: now, calendar: .current)) of \(lock.opensPerDay) opens left today"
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
            BigButton(title: "Open", detail: "\(lock.challenge.short) first") {
                model.begin([lock.id], purpose: .open)
            }
            .accessibilityIdentifier("open \(lock.name)")
        case .unlocked:
            BigButton(title: "Lock it now", prominent: false) { model.attempt { try Engine.relock(lock.id) } }
        case .off, .idle, .waiting, .ready:
            EmptyView()
        }
    }
}

struct TodayCard: View {
    @EnvironmentObject private var model: Model
    let now: Date

    var body: some View {
        let state = model.state
        let walked = state.events.filter { $0.kind == .resisted && Calendar.current.isDate($0.date, inSameDayAs: now) }.count
        Card {
            Text("Today").font(.headline)
            HStack(alignment: .top) {
                stat(state.opensToday(now: now, calendar: .current), "opened")
                stat(walked, "walked away")
                stat(state.locks.reduce(0) { $0 + state.opensLeft($1, now: now, calendar: .current) }, "opens left")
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
