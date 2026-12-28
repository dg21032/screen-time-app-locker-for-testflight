import Charts
import DeviceActivity
import LockCore
import ManagedSettings
import SwiftUI

/// Hours on this iPhone. Apple shows them only inside the Report extension, which can't pass them on, so these views
/// run there and Holdfast itself never sees the numbers.
struct UsageReport {
    struct App: Identifiable {
        let id: String
        var token: ApplicationToken?
        var name: String, seconds: TimeInterval, pickups: Int
    }
    struct Group: Identifiable {
        var id: String { name }
        var name: String, seconds: TimeInterval
    }
    var totals: UsageTotals
    var pickups = 0
    var groups: [Group] = []
    var apps: [App] = []
}

extension DeviceActivityReport.Context {
    /// The extension can't read the chosen look, so its name says it.
    static func summary(_ look: Look) -> Self { Self("summary.\(look.rawValue)") }
    static func breakdown(_ look: Look) -> Self { Self("breakdown.\(look.rawValue)") }
}

/// Today's hours over a week of bars.
struct UsageSummary: View {
    let report: UsageReport

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(hoursAndMinutes(report.totals.today)).font(.system(size: 44, weight: .semibold)).tracking(-1.4).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text("Today").font(.subheadline).foregroundStyle(Theme.dim)
                }
                Spacer(minLength: 12)
                if let average = report.totals.average {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(hoursAndMinutes(average)).font(.title3.weight(.medium)).monospacedDigit()
                        Text("Usual day").font(.subheadline).foregroundStyle(Theme.dim)
                    }
                }
            }
            UsageBars(days: report.totals.days)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.text).background(Theme.ink)
    }
}

private struct UsageBars: View {
    let days: [UsageDay]
    @State private var picked: Date?

    var body: some View {
        let day = picked.flatMap { p in days.first { Calendar.current.isDate($0.day, inSameDayAs: p) } }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(day.map { $0.day.formatted(.dateTime.weekday(.wide)) } ?? "Last 7 days").fontWeight(.medium)
                Spacer()
                Text(hoursAndMinutes(day?.seconds ?? days.reduce(0) { $0 + $1.seconds })).fontWeight(.medium).monospacedDigit()
            }
            Chart(days, id: \.day) { d in
                BarMark(x: .value("Day", d.day, unit: .day), y: .value("Hours", d.seconds / 3600), width: .fixed(20))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    .foregroundStyle(Theme.mint.opacity(day == nil || day == d ? 1 : 0.4))
                    .accessibilityLabel(d.day.formatted(.dateTime.weekday(.wide)))
                    .accessibilityValue(hoursAndMinutes(d.seconds))
            }
            .chartYScale(domain: 0...max(1, (days.map(\.seconds).max() ?? 0) / 3600))
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true).foregroundStyle(Theme.dim)
                }
            }
            .chartPlotStyle { $0.overlay(alignment: .bottom) { Line() } }
            .chartXSelection(value: $picked)
            .frame(height: 96)
        }
    }
}

/// Where the hours went.
struct UsageBreakdown: View {
    let report: UsageReport

    var body: some View {
        PageBody {
            Card {
                Text(hoursAndMinutes(report.totals.total)).font(.system(size: 52, weight: .semibold)).tracking(-1.8).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                if report.totals.days.count > 1, let average = report.totals.average { SpecRow(title: "Usual day", value: hoursAndMinutes(average)) }
                SpecRow(title: "Pickups", value: "\(report.pickups)")
            }
            if report.apps.isEmpty {
                Card { Text("No screen time yet. It can take a while to show up after you allow access.").foregroundStyle(Theme.dim) }
            } else {
                Card("Kinds of app") {
                    ForEach(report.groups) { row($0.name, $0.seconds, of: report.groups[0].seconds) { EmptyView() } }
                }
                Card("Apps") {
                    ForEach(report.apps) { app in
                        row(app.name, app.seconds, of: report.apps[0].seconds) {
                            if let token = app.token { Label(token).labelStyle(.iconOnly).accessibilityHidden(true) }
                        }
                    }
                }
            }
        }
        .foregroundStyle(Theme.text).background(Theme.ink)
    }

    private func row<Icon: View>(_ name: String, _ seconds: TimeInterval, of most: TimeInterval, @ViewBuilder icon: () -> Icon) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                icon()
                Text(name).fontWeight(.medium).lineLimit(1)
                Spacer(minLength: 8)
                Text(hoursAndMinutes(seconds)).monospacedDigit().foregroundStyle(Theme.dim)
            }
            Bar(value: seconds / max(1, most))
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
