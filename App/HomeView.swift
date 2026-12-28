import LockCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: Model
    @State private var adding = false
    @State private var focusing = false
    @State private var wanted: ProFeature?
    @ObservedObject private var store = Store.shared

    var body: some View {
        NavigationStack(path: $model.path) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                PageBody {
                    if model.state.locks.isEmpty {
                        empty
                    } else {
                        let focus = model.state.focusEnd(now: context.date)
                        if let focus { FocusCard(until: focus, now: context.date) }
                        ForEach(model.state.locks) { LockCard(lock: $0, now: context.date) }
                        Card {
                            if focus == nil { BigButton(title: "Start a focus session", icon: "scope", prominent: false) { focusing = true } }
                            BigButton(title: "Lock more apps", icon: "plus", prominent: false) {
                                if store.plan.canAddLock(having: model.state.locks.count) { adding = true } else { wanted = .locks }
                            }
                        }
                    }
                }
            }
            .background(Theme.ink)
            .navigationTitle("Holdfast")
            .settingsButton()
            .navigationDestination(for: UUID.self) { LockView(id: $0) }
            .sheet(isPresented: $adding) { EditorView(lock: nil) }
            .sheet(isPresented: $focusing) { FocusView() }
            .proSheet($wanted)
        }
    }

    private var empty: some View {
        Card {
            Text("Nothing is locked").font(.title2.weight(.semibold))
            Text("Pick an app you open too often. It then opens only after a challenge: a timer, math, a lesson or exercise.")
                .foregroundStyle(Theme.dim)
            BigButton(title: "Lock an app", icon: "plus") { adding = true }
        }
    }
}

private struct LockCard: View {
    @EnvironmentObject private var model: Model
    let lock: Lock
    let now: Date

    var body: some View {
        let status = model.state.status(lock, now: now, calendar: .current)
        let left = model.state.opensLeft(lock, now: now, calendar: .current)
        Card {
            NavigationLink(value: lock.id) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        LockIcon(lock: lock)
                        Text(lock.name).font(.title2.weight(.semibold)).tracking(-0.4)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.dim)
                    }
                    if case .unlocked(let until) = status {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Open").fontWeight(.medium)
                            Spacer()
                            Text(countdown(to: until, now: now)).font(.system(.largeTitle, weight: .medium)).tracking(-1).monospacedDigit()
                        }
                        .foregroundStyle(Theme.signal)
                    } else {
                        HStack {
                            Text(name(status))
                            Spacer()
                            if lock.enabled { Text("\(left) of \(lock.opensPerDay) opens left").monospacedDigit() }
                        }
                        .font(.subheadline).foregroundStyle(Theme.dim)
                        if lock.enabled { Pips(filled: left, total: lock.opensPerDay) }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press())
            .accessibilityLabel("\(lock.name), \(spoken(status, left))")
            OpenButton(lock: lock, status: status, now: now)
        }
    }

    private func name(_ status: LockStatus) -> String {
        switch status {
        case .off: "Turned off"
        case .idle: "Not locked right now"
        case .locked, .waiting, .ready: "Locked"
        case .unlocked: "Open"
        }
    }
    private func spoken(_ status: LockStatus, _ left: Int) -> String {
        switch status {
        case .off, .idle: name(status)
        case .locked, .waiting, .ready: "Locked, \(left) of \(lock.opensPerDay) opens left today"
        case .unlocked(let until): "Open for \(countdown(to: until, now: now))"
        }
    }
}

/// The one thing you can do with a lock right now. Locking again is the loud one, opening isn't.
struct OpenButton: View {
    @EnvironmentObject private var model: Model
    let lock: Lock
    let status: LockStatus
    let now: Date

    var body: some View {
        switch status {
        case .locked where model.state.focusEnd(now: now) != nil:
            Text("Opens again after focus.").font(.subheadline).foregroundStyle(Theme.dim)
        case .locked where model.state.opensLeft(lock, now: now, calendar: .current) == 0:
            Text("No opens left today. Try again tomorrow.").font(.subheadline).foregroundStyle(Theme.dim)
        case .locked:
            BigButton(title: "Open", detail: "\(lock.challenge.short) first", prominent: false) {
                model.begin([lock.id], purpose: .open)
            }
            .accessibilityIdentifier("open \(lock.name)")
        case .unlocked:
            BigButton(title: "Lock it now", icon: "lock.fill") { Task { await model.ask { try Engine.relock(lock.id) } } }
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
        Card("Today") {
            Matrix(columns: 3) {
                StatCell(value: state.opensToday(now: now, calendar: .current), label: "Opened")
                StatCell(value: walked, label: "Walked away")
                StatCell(value: state.locks.filter(\.enabled).reduce(0) { $0 + state.opensLeft($1, now: now, calendar: .current) }, label: "Opens left")
            }
        }
    }
}

struct StatCell: View {
    let value: Int, label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(value)").font(.system(size: 44, weight: .medium)).tracking(-1.5).lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(.footnote).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.ink)
        .accessibilityElement(children: .combine)
    }
}
