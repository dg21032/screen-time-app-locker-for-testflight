import FamilyControls
import LockCore
import ManagedSettings
import SwiftUI

enum Theme {
    static let deep = Color(red: 0.07, green: 0.20, blue: 0.19)
    static let paper = Color(red: 0.95, green: 0.95, blue: 0.90)
    static let amber = Color(red: 0.96, green: 0.74, blue: 0.36)
    /// Main buttons: deep green in light mode, amber in dark mode.
    static let action = Color(UIColor { UIColor($0.userInterfaceStyle == .dark ? amber : deep) })
    static let onAction = Color(UIColor { UIColor($0.userInterfaceStyle == .dark ? deep : paper) })
    static let quiet = action.opacity(0.13)
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Full-width button used for the one main action in a card or screen.
struct BigButton: View {
    let title: String
    var detail: String?
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.footnote).opacity(0.85) }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(prominent ? Theme.onAction : Color.primary)
            .background(prominent ? Theme.action : Theme.quiet,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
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
                if total > limit { Text("+\(total - limit)").font(.subheadline.bold()).foregroundStyle(.secondary) }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Tappable preset times, plus "Custom".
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
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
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
        .padding(.vertical, 4)
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(on ? Theme.onAction : Color.primary)
                .background(on ? Theme.action : Theme.quiet,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
