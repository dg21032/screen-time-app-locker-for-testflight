import AppIntents
import Charts
import LockCore
import SwiftUI
import UserNotifications

struct FocusView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("focusSeconds") private var seconds = 25 * 60

    var body: some View {
        NavigationStack {
            PageBody {
                Card {
                    Text("Shut everything").font(.title2.weight(.semibold)).tracking(-0.4)
                    Text("Every lock closes, even ones that aren't locked right now. Nothing opens until the time is up.").foregroundStyle(Theme.dim)
                }
                Card("For how long") {
                    TimeChips(presets: [25, 50, 90, 120, 180].map { $0 * 60 }, seconds: $seconds) {
                        Count(title: "\(seconds / 60) minutes", value: Binding(get: { seconds / 60 }, set: { seconds = $0 * 60 }),
                              range: AppState.focusRange, step: 5)
                    }
                }
                Card {
                    BigButton(title: "Start focus", icon: "scope") { Task { await model.startFocus(minutes: seconds / 60) }; dismiss() }
                    Text("You can't stop it early. Don't lock anything you might need, like Maps or Messages.")
                        .font(.subheadline).foregroundStyle(Theme.signal)
                }
            }
            .navigationTitle("Focus").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } } }
        }
    }
}

struct FocusCard: View {
    let until: Date, now: Date
    var body: some View {
        Card {
            Text("Focus is on").fontWeight(.medium).foregroundStyle(Theme.signal)
            Text(countdown(to: until, now: now)).font(.system(size: 64, weight: .medium)).tracking(-2).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(Theme.signal)
            Text("Everything stays locked until \(until.formatted(date: .omitted, time: .shortened)).").foregroundStyle(Theme.dim)
        }
    }
}

// MARK: Weekly review

struct WeekCard: View {
    let state: AppState, now: Date

    var body: some View {
        let days = state.lastDays(7, now: now, calendar: .current)
        let most = max(1, days.map { max($0.opened, $0.walkedAway) }.max() ?? 1)
        Card("Last 7 days") {
            WeekBars(title: "Opened", days: days, value: \.opened, most: most)
            WeekBars(title: "Walked away", days: days, value: \.walkedAway, most: most)
            if let change = state.opensChange(now: now, calendar: .current) {
                SpecRow(title: "Compared with the week before", value: change == 0 ? "Same opens" : "\(abs(change)) \(change < 0 ? "fewer" : "more") open\(abs(change) == 1 ? "" : "s")")
            }
            if let hour = state.temptingHour(now: now, calendar: .current) {
                SpecRow(title: "Most tempted", value: "\(clock(hour)) to \(clock(hour + 3))")
            }
            let focus = state.focusMinutes(days: 7, now: now, calendar: .current)
            if focus > 0 { SpecRow(title: "Time in focus", value: shortTime(focus * 60)) }
        }
    }

    private func clock(_ hour: Int) -> String {
        (Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: now) ?? now).formatted(.dateTime.hour())
    }
}

/// One measure per chart, on the same scale, so nothing depends on telling colours apart.
private struct WeekBars: View {
    let title: String, days: [DayCount], value: KeyPath<DayCount, Int>, most: Int
    @State private var picked: Date?

    var body: some View {
        let day = picked.flatMap { p in days.first { Calendar.current.isDate($0.day, inSameDayAs: p) } }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                if let day { Text(day.day, format: .dateTime.weekday(.wide)).foregroundStyle(Theme.dim) }
                Text("\(day?[keyPath: value] ?? days.reduce(0) { $0 + $1[keyPath: value] })").fontWeight(.medium).monospacedDigit()
            }
            Chart(days, id: \.day) { d in
                BarMark(x: .value("Day", d.day, unit: .day), y: .value(title, d[keyPath: value]), width: .fixed(20))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    .foregroundStyle(Theme.mint.opacity(day == nil || day == d ? 1 : 0.4))
            }
            .chartYScale(domain: 0...most)
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true).foregroundStyle(Theme.dim)
                }
            }
            .chartPlotStyle { $0.overlay(alignment: .bottom) { Line() } }
            .chartXSelection(value: $picked)
            .frame(height: 88)
        }
        .padding(.bottom, 4)
    }
}

// MARK: Reminder

@MainActor
enum Reminders {
    private static let ids = (0..<7).map { "reminder.\($0)" }

    static func allowed() async -> Bool {
        if Engine.isDemo { return true }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Plans the next week again. Cheap enough to call after any change.
    static func refresh(_ learn: LearnState) {
        if Engine.isDemo { return }
        let center = UNUserNotificationCenter.current(), now = Date()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard let minute = UserDefaults.standard.object(forKey: "remindAt") as? Int else { return }
        let met = learn.doneToday(now: now, calendar: .current) >= learn.dailyGoal
        for (i, date) in Reminder.dates(minuteOfDay: minute, goalMet: met, now: now, calendar: .current).enumerated() {
            let content = UNMutableNotificationContent(), due = learn.due(now: date).count
            content.title = "Time for a lesson"
            content.body = due > 0 ? "You have \(due) idea\(due == 1 ? "" : "s") to review." : "A few minutes keeps your streak going."
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            center.add(UNNotificationRequest(identifier: ids[i], content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        }
    }
}

// MARK: Shortcuts and Siri

struct StartFocusIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Focus Session"
    static var description = IntentDescription("Shuts every lock in Holdfast for a while. It can't be stopped early.")
    static var openAppWhenRun = true

    @Parameter(title: "Minutes", default: 25, inclusiveRange: (5, 240))
    var minutes: Int

    static var parameterSummary: some ParameterSummary { Summary("Focus for \(\.$minutes) minutes") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let until = await Model.shared.startFocus(minutes: minutes) else { return .result(dialog: "Focus couldn't start. Holdfast shows why.") }
        return .result(dialog: "Everything is locked until \(until.formatted(date: .omitted, time: .shortened)).")
    }
}

struct HoldfastShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocusIntent(), phrases: ["Start focus in \(.applicationName)", "Start a \(.applicationName) focus session"],
                    shortTitle: "Start Focus", systemImageName: "scope")
    }
}
