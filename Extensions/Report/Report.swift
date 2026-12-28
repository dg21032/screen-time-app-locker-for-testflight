import DeviceActivity
import LockCore
import ManagedSettings
import SwiftUI

/// Draws screen time for the Progress tab. iOS runs it apart from Holdfast, with no network and no way to pass the numbers on.
@main
struct ReportExtension: DeviceActivityReportExtension {
    var body: some DeviceActivityReportScene {
        UsageScene(context: .summary(.light), days: 7) { Dressed(look: .light, report: $0, content: UsageSummary.init) }
        UsageScene(context: .summary(.afternoon), days: 7) { Dressed(look: .afternoon, report: $0, content: UsageSummary.init) }
        UsageScene(context: .summary(.dark), days: 7) { Dressed(look: .dark, report: $0, content: UsageSummary.init) }
        UsageScene(context: .breakdown(.light)) { Dressed(look: .light, report: $0, content: UsageBreakdown.init) }
        UsageScene(context: .breakdown(.afternoon)) { Dressed(look: .afternoon, report: $0, content: UsageBreakdown.init) }
        UsageScene(context: .breakdown(.dark)) { Dressed(look: .dark, report: $0, content: UsageBreakdown.init) }
    }
}

private struct Dressed<Content: View>: View {
    let content: Content
    let look: Look
    init(look: Look, report: UsageReport, content: (UsageReport) -> Content) {
        Theme.palette = look.palette // before the views read their colours
        self.look = look
        self.content = content(report)
    }
    var body: some View { content.preferredColorScheme(look.palette.isDark ? .dark : .light) }
}

private struct UsageScene<Content: View>: DeviceActivityReportScene {
    let context: DeviceActivityReport.Context
    /// nil shows as many days as were asked for.
    var days: Int?
    let content: (UsageReport) -> Content

    func makeConfiguration(representing data: DeviceActivityResults<DeviceActivityData>) async -> UsageReport {
        var found: [UsageDay] = [], groups: [String: TimeInterval] = [:], apps: [String: UsageReport.App] = [:], pickups = 0
        var asked = 1
        for await person in data {
            if case .daily(let during) = person.segmentInterval {
                asked = max(asked, (Calendar.current.dateComponents([.day], from: during.start, to: during.end).day ?? 0) + 1)
            }
            for await day in person.activitySegments {
                found.append(.init(day: day.dateInterval.start, seconds: day.totalActivityDuration))
                pickups += day.totalPickupsWithoutApplicationActivity
                for await group in day.categories {
                    groups[group.category.localizedDisplayName ?? "Other", default: 0] += group.totalActivityDuration
                    for await use in group.applications {
                        let app = use.application, name = app.localizedDisplayName ?? app.bundleIdentifier ?? "App"
                        let id = app.bundleIdentifier ?? name
                        var entry = apps[id] ?? .init(id: id, token: app.token, name: name, seconds: 0, pickups: 0)
                        entry.seconds += use.totalActivityDuration
                        entry.pickups += use.numberOfPickups
                        apps[id] = entry
                        pickups += use.numberOfPickups
                    }
                }
            }
        }
        return UsageReport(
            totals: UsageTotals(found, last: days ?? asked, now: Date(), calendar: .current), pickups: pickups,
            groups: groups.filter { $0.value >= 60 }.sorted { $0.value > $1.value }.map { .init(name: $0.key, seconds: $0.value) },
            apps: Array(apps.values.filter { $0.seconds >= 60 }.sorted { $0.seconds > $1.seconds }.prefix(40)))
    }
}
