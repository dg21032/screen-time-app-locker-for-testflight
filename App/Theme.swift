import FamilyControls
import LockCore
import ManagedSettings
import SwiftUI

/// Colours of the look on screen. `accent` is for what you press or picked, `mint` for progress, and
/// `signal` marks only what's live or needs a look.
enum Theme {
    static var palette = Looks.now().palette
    static var ink: Color { color(palette.ink) }
    static var fill: Color { color(palette.fill) }
    static var line: Color { color(palette.line) }
    static var text: Color { color(palette.text) }
    static var dim: Color { color(palette.dim) }
    static var accent: Color { color(palette.accent) }
    static var onAccent: Color { color(palette.onAccent) }
    static var mint: Color { color(palette.mint) }
    static var signal: Color { color(palette.signal) }
    static var danger: Color { color(palette.danger) }
    private static func color(_ hex: UInt32) -> Color { Color(uiColor: UIColor(hex: hex)) }

    static let shape = RoundedRectangle(cornerRadius: 3)

    /// Flat system bars that match the pages.
    @MainActor static func apply() {
        let bar = UINavigationBarAppearance()
        if #available(iOS 26, *) {
            bar.configureWithTransparentBackground() // the page shows through, and iOS fades what scrolls under it
        } else {
            bar.configureWithOpaqueBackground()
            bar.backgroundColor = UIColor(ink)
            bar.shadowColor = .clear
        }
        let large = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: .systemFont(ofSize: 36, weight: .semibold))
        bar.largeTitleTextAttributes = [.font: large, .kern: -1.0, .foregroundColor: UIColor(text)]
        bar.titleTextAttributes = [.foregroundColor: UIColor(text)]
        UINavigationBar.appearance().standardAppearance = bar
        UINavigationBar.appearance().compactAppearance = bar
        UINavigationBar.appearance().scrollEdgeAppearance = bar

        let tabs = UITabBarAppearance()
        tabs.configureWithOpaqueBackground()
        tabs.backgroundColor = UIColor(ink)
        tabs.shadowColor = UIColor(line)
        for item in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
            item.normal.iconColor = UIColor(dim)
            item.normal.titleTextAttributes = [.foregroundColor: UIColor(dim)]
            item.selected.iconColor = UIColor(mint)
            item.selected.titleTextAttributes = [.foregroundColor: UIColor(text)]
        }
        UITabBar.appearance().standardAppearance = tabs
        UITabBar.appearance().scrollEdgeAppearance = tabs
    }
}

// MARK: Layout

struct Line: View {
    var body: some View { Theme.line.frame(height: 1).accessibilityHidden(true) }
}

/// A scrolling page of `Card`s.
struct PageBody<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            Spread { content }.padding(.horizontal, 16).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.ink)
    }
}

/// One section of a page, ruled off from the one above it.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.dim).accessibilityAddTraits(.isHeader) }
            content
        }
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Line() }
    }
}

/// A name on the left and its value on the right.
struct SpecRow: View {
    let title: String, value: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).foregroundStyle(Theme.dim)
            Spacer(minLength: 0)
            Text(value).fontWeight(.medium).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Cells split by hairlines.
struct Matrix<Content: View>: View {
    var columns = 2
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 1), count: columns), spacing: 1) { content }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // cells can't grow sideways
            .padding(1).background(Theme.line)
            .clipShape(Theme.shape)
    }
}

// MARK: Controls

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1).contentShape(Rectangle())
    }
}

/// Full-width button. Prominent for the one thing a screen wants you to do.
struct BigButton: View {
    let title: String
    var detail: String?
    var icon = "arrow.right"
    var prominent = true
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    private var solid: Bool { prominent && enabled }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(title).fontWeight(.semibold).monospacedDigit().multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let detail {
                    Text(detail).font(.subheadline).opacity(0.75).multilineTextAlignment(.trailing)
                } else if enabled {
                    Image(systemName: icon).font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            // Disabled ones often say what's missing, so they stay easy to read.
            .foregroundStyle(solid ? Theme.onAccent : enabled ? Theme.text : Theme.dim)
            .background(solid ? Theme.accent : Theme.fill, in: Theme.shape)
            .overlay { if !solid { Theme.shape.strokeBorder(Theme.line) } }
        }
        .buttonStyle(Press())
    }
}

/// Pick one of a few, side by side.
struct Segments<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let on = selection == option
                Button { selection = option } label: {
                    Text(title(option)).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .foregroundStyle(on ? Theme.onAccent : Theme.text)
                        .background(on ? Theme.accent : Color.clear)
                }
                .buttonStyle(Press())
                .overlay(alignment: .leading) { if option != options.first { Theme.line.frame(width: 1) } }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // segments can't grow sideways
        .clipShape(Theme.shape)
        .overlay { Theme.shape.strokeBorder(Theme.line) }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// A number with less and more keys. Hold one to keep going.
struct Count: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1

    var body: some View {
        HStack(spacing: 0) {
            Text(title).fontWeight(.medium).monospacedDigit()
            Spacer(minLength: 12)
            HStack(spacing: 0) {
                key("minus", "Less", -step).disabled(value <= range.lowerBound)
                Theme.line.frame(width: 1, height: 44)
                key("plus", "More", step).disabled(value >= range.upperBound)
            }
            .overlay { Theme.shape.strokeBorder(Theme.line) }
        }
        .sensoryFeedback(.selection, trigger: value)
    }

    private func key(_ icon: String, _ label: String, _ change: Int) -> some View {
        Button { value = min(max(value + change, range.lowerBound), range.upperBound) } label: {
            Image(systemName: icon).fontWeight(.medium).frame(width: 52, height: 44)
        }
        .buttonStyle(Press()).buttonRepeatBehavior(.enabled)
        .accessibilityLabel("\(label), \(title)")
    }
}

extension View {
    /// The box around anything you type into.
    func field() -> some View {
        background(Theme.fill, in: Theme.shape).overlay { Theme.shape.strokeBorder(Theme.line) }
    }
}

// MARK: Gauges. The number is always written next to them, so VoiceOver skips them.

struct Bar: View {
    let value: Double
    var color = Theme.mint
    var body: some View {
        Theme.line.frame(height: 3)
            .overlay(alignment: .leading) { GeometryReader { g in color.frame(width: g.size.width * min(max(value, 0), 1)) } }
            .accessibilityHidden(true)
    }
}

/// One mark for each, filled for the ones that count.
struct Pips: View {
    let filled: Int, total: Int
    var color = Theme.mint
    var body: some View {
        if total > 20 {
            Bar(value: Double(filled) / Double(total), color: color)
        } else if total > 0 {
            HStack(spacing: 3) {
                ForEach(0..<total, id: \.self) { i in (i < filled ? color : Theme.line).frame(height: 3) }
            }
            .accessibilityHidden(true)
        }
    }
}

/// The real icons of the locked apps. Only iOS knows what they are.
struct AppIcons: View {
    let selection: FamilyActivitySelection?
    var limit = 6

    var body: some View {
        if let s = selection {
            let total = s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
            let apps = Array(s.applicationTokens.prefix(limit))
            let categories = Array(s.categoryTokens.prefix(limit - apps.count))
            let sites = Array(s.webDomainTokens.prefix(limit - apps.count - categories.count))
            HStack(spacing: 8) {
                ForEach(apps, id: \.self) { Label($0).labelStyle(.iconOnly) }
                ForEach(categories, id: \.self) { Label($0).labelStyle(.iconOnly) }
                ForEach(sites, id: \.self) { Label($0).labelStyle(.iconOnly) }
                if total > limit { Text("+\(total - limit)").font(.subheadline.bold()).foregroundStyle(Theme.dim) }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// What a lock covers, to go in front of its name.
struct LockIcon: View {
    let lock: Lock?
    var limit = 3

    var body: some View {
        if let s = lock?.activitySelection, !(s.applicationTokens.isEmpty && s.categoryTokens.isEmpty && s.webDomainTokens.isEmpty) {
            AppIcons(selection: s, limit: limit)
        } else {
            Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Theme.mint)
                .frame(width: 30, height: 30).background(Theme.fill, in: Theme.shape).accessibilityHidden(true)
        }
    }
}

/// Preset times, plus "Custom".
struct TimeChips<Custom: View>: View {
    let presets: [Int] // seconds
    @Binding var seconds: Int
    @State private var customizing: Bool
    private let custom: Custom

    init(presets: [Int], seconds: Binding<Int>, @ViewBuilder custom: () -> Custom) {
        self.presets = presets
        _seconds = seconds
        _customizing = State(initialValue: !presets.contains(seconds.wrappedValue))
        self.custom = custom()
    }

    var body: some View {
        VStack(spacing: 14) {
            Matrix(columns: 3) {
                ForEach(presets, id: \.self) { value in
                    chip(shortTime(value), on: !customizing && seconds == value) {
                        seconds = value
                        customizing = false
                    }
                }
                chip("Custom", on: customizing) { customizing = true }
            }
            if customizing { custom }
        }
        .sensoryFeedback(.selection, trigger: seconds)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(on ? Theme.onAccent : Theme.text)
                .background(on ? Theme.accent : Theme.ink)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

func countdown(to date: Date, now: Date) -> String {
    let left = Int(max(0, date.timeIntervalSince(now)).rounded(.up))
    return Duration.seconds(left).formatted(.time(pattern: left >= 3600 ? .hourMinuteSecond : .minuteSecond))
}

extension Rule {
    var summary: String {
        switch self {
        case .always: return "All the time"
        case .dailyLimit(let m): return "After \(shortTime(m * 60)) of use a day"
        case .schedule(let w): return "\(clock(w.startMinute)) to \(clock(w.endMinute)), \(days(w.weekdays))"
        }
    }
    private func clock(_ minute: Int) -> String {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
            .formatted(date: .omitted, time: .shortened)
    }
    private func days(_ days: Set<Int>) -> String {
        if days.count == 7 { return "every day" }
        if days == Set(2...6) { return "weekdays" }
        if days == [1, 7] { return "weekends" }
        return days.sorted().map { Calendar.current.shortStandaloneWeekdaySymbols[$0 - 1] }.formatted()
    }
}
