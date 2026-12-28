import DeviceActivity
import LockCore
import SwiftUI

/// On the Progress tab. Apple approves the Report extension separately, so a build can come without it.
struct UsageCard: View {
    static let isAvailable: Bool = {
        #if DEBUG
        if Engine.isDemo { return ProcessInfo.processInfo.arguments.contains("-hours") }
        #endif
        return FileManager.default.fileExists(atPath: Bundle.main.bundleURL.appending(path: "Extensions/Report.appex").path)
    }()
    @State private var showsAll = false
    @ScaledMetric private var height: CGFloat = 250

    var body: some View {
        Card("Screen time") {
            UsageView(context: .summary(Looks.now()), days: 7).frame(height: height)
            BigButton(title: "See where it went", prominent: false) { showsAll = true }
        }
        .navigationDestination(isPresented: $showsAll) { UsagePage() }
    }
}

struct UsagePage: View {
    @State private var days = 1
    var body: some View {
        VStack(spacing: 0) {
            Segments(options: [1, 7], selection: $days) { $0 == 1 ? "Today" : "Last 7 days" }.padding(16)
            UsageView(context: .breakdown(Looks.now()), days: days)
        }
        .background(Theme.ink)
        .navigationTitle("Screen time").navigationBarTitleDisplayMode(.inline)
    }
}

private struct UsageView: View {
    let context: DeviceActivityReport.Context, days: Int

    var body: some View {
        #if DEBUG
        if Engine.isDemo { if days == 7, context.rawValue.hasPrefix("summary") { UsageSummary(report: .sample(days)) } else { UsageBreakdown(report: .sample(days)) } } else { report }
        #else
        report
        #endif
    }

    private var report: some View {
        let now = Date(), today = Calendar.current.startOfDay(for: now)
        let from = Calendar.current.date(byAdding: .day, value: 1 - days, to: today) ?? today
        return ZStack {
            Text("Loading").foregroundStyle(Theme.dim) // iOS takes a moment to start the report over it
            DeviceActivityReport(context, filter: DeviceActivityFilter(segment: .daily(during: DateInterval(start: from, end: now)), users: .all, devices: .init([.iPhone])))
                .id("\(context.rawValue) \(days)")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
private extension UsageReport {
    static func sample(_ days: Int) -> UsageReport {
        let now = Date(), hours = [3.4, 4.1, 2.8, 5.2, 3.9, 3.1, 2.2]
        let scale = days == 1 ? 1.0 : 11.0
        return UsageReport(
            totals: UsageTotals((0..<days).map { .init(day: now - Double($0) * 86400, seconds: hours[6 - $0] * 3600) }, last: days, now: now, calendar: .current),
            pickups: Int(41 * scale),
            groups: [("Social", 58.0), ("Entertainment", 37), ("Productivity & Finance", 21), ("Information & Reading", 16)].map { .init(name: $0, seconds: $1 * 60 * scale) },
            apps: [("Social", 46.0, 18), ("Video", 31, 6), ("Messages", 17, 12), ("Mail", 14, 5), ("News", 9, 3), ("Maps", 6, 1)].map {
                .init(id: $0, token: nil, name: $0, seconds: $1 * 60 * scale, pickups: $2) })
    }
}
#endif
