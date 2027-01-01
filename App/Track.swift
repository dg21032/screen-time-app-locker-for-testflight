import LockCore
import SwiftUI

extension AppState {
    /// Days in a row, up to today.
    var onTrack: Int { Self.summary(of: trackDays(now: Date(), calendar: .current)).current }
}

func dayCount(_ n: Int) -> String { "\(n) day\(n == 1 ? "" : "s")" }

extension TrackMark.Kind {
    func reason(_ lock: String?) -> String {
        let name = lock.map { " \($0)" } ?? " this lock"
        let of = lock.map { " to \($0)" } ?? ""
        switch self {
        case .started, .stopped: return ""
        case .overLimit: return "You opened\(name) after its daily limit"
        case .moreOpens: return "You added opens\(of)"
        case .moreTime: return "You added time\(of)"
        case .looserRule: return "You made\(name) lock less often"
        case .fewerApps: return "You took something out of\(name)"
        case .turnedOff: return "You turned\(name) off"
        case .deleted: return "You deleted\(name)"
        case .accessOff: return "Screen Time access was turned off"
        }
    }
}

/// How long someone has kept to their own limits.
struct TrackCard: View {
    let state: AppState, now: Date

    var body: some View {
        let days = state.trackDays(now: now, calendar: .current), sum = AppState.summary(of: days)
        if !days.isEmpty {
            Card("On track") {
                Matrix(columns: 3) {
                    StatCell(value: sum.current, label: sum.current == 1 ? "Day in a row" : "Days in a row")
                    StatCell(value: sum.best, label: "Longest run")
                    StatCell(value: sum.total, label: "Days in total")
                }
                TrackGrid(days: days, now: now)
                if let last = days.last(where: { !$0.slips.isEmpty }), let slip = last.slips.last, last.day > now - 28 * 86400 {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(Theme.signal).accessibilityHidden(true)
                        Text("\(title(last.day)): \(slip.kind.reason(slip.lock)).").font(.subheadline)
                    }
                }
                Text("A day counts when you don't open anything past its daily limit, add opens or time, or turn off or delete a lock. Deleting Holdfast starts you over.")
                    .font(.footnote).foregroundStyle(Theme.dim)
            }
        }
    }

    private func title(_ day: Date) -> String {
        if Calendar.current.isDate(day, inSameDayAs: now) { return "Today" }
        return day.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// The last four weeks, ending today. A slip has a cross as well as its own colour.
private struct TrackGrid: View {
    let days: [TrackDay], now: Date

    var body: some View {
        let today = Calendar.current.startOfDay(for: now)
        let known = Dictionary(days.suffix(40).map { ($0.day, $0) }) { a, _ in a }
        let shown = (0..<28).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: today) }.map { Calendar.current.startOfDay(for: $0) }
        let good = shown.filter { known[$0]?.isOnTrack == true }.count, slipped = shown.filter { known[$0]?.slips.isEmpty == false }.count
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(shown, id: \.self) { cell($0, known[$0]) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // cells can't grow sideways
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 4 weeks: \(dayCount(good)) on track, \(dayCount(slipped)) off track")
    }

    private func cell(_ date: Date, _ day: TrackDay?) -> some View {
        let good = day?.isOnTrack == true, slipped = day?.slips.isEmpty == false
        return Group {
            if slipped { Image(systemName: "xmark").fontWeight(.bold) } else { Text(date, format: .dateTime.day()).monospacedDigit() }
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(good ? Theme.ink : slipped ? Theme.signal : Theme.dim)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background(good ? Theme.mint : Color.clear, in: Theme.shape)
        .overlay { if !good { Theme.shape.strokeBorder(slipped ? Theme.signal : Theme.line) } }
    }
}
