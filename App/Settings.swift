import LockCore
import SwiftUI

/// The look on screen and the profile. Changing the look rebuilds the app's views in the new colours.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published private(set) var chosen = Looks.chosen
    @Published private(set) var shown = Looks.now()
    @Published var profile = AppSettings.savedProfile() {
        didSet { if let data = try? JSONEncoder().encode(profile) { UserDefaults.standard.set(data, forKey: "profile") } }
    }

    /// Minutes after midnight, or nil when it's off.
    @Published private(set) var remindAt = UserDefaults.standard.object(forKey: "remindAt") as? Int
    @Published var reminderRefused = false

    func remind(at minute: Int?) {
        remindAt = minute
        UserDefaults.standard.set(minute, forKey: "remindAt")
        Reminders.refresh(Model.shared.learn)
        guard minute != nil else { return reminderRefused = false }
        Task {
            guard await !Reminders.allowed() else { return reminderRefused = false }
            remindAt = nil
            UserDefaults.standard.removeObject(forKey: "remindAt")
            reminderRefused = true
        }
    }

    private static func savedProfile() -> Profile {
        UserDefaults.standard.data(forKey: "profile").flatMap { try? JSONDecoder().decode(Profile.self, from: $0) } ?? Profile()
    }

    func choose(_ look: Look) {
        Looks.chosen = look
        chosen = look
        show(Looks.now())
    }

    /// Follows the time of day, but never while a challenge or sheet is open: rebuilding would lose what's in it.
    func followTheDay() {
        guard Model.shared.wait == nil, !Model.shared.showsSettings, !Self.windows.contains(where: { $0.rootViewController?.presentedViewController != nil })
        else { return }
        show(Looks.now())
    }

    /// Alerts, menus and the keyboard take their colours from the window.
    func dressWindows() {
        for window in Self.windows {
            window.overrideUserInterfaceStyle = shown.palette.isDark ? .dark : .light
            window.tintColor = UIColor(Theme.text)
        }
    }

    private func show(_ look: Look) {
        if look != shown {
            Theme.palette = look.palette
            Theme.apply()
            shown = look
        }
        dressWindows()
    }

    private static var windows: [UIWindow] { UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows) }
}

struct SettingsView: View {
    @EnvironmentObject private var model: Model
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var social = Friends.shared
    @ObservedObject private var store = Store.shared
    @State private var wanted: ProFeature?
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            PageBody {
                profile
                PlanCard()
                Card("Look") {
                    Segments(options: Look.allCases, selection: Binding(get: { settings.chosen }, set: { look in
                        if store.plan.allows(look) { settings.choose(look) } else { wanted = .looks }
                    })) { $0.label }
                    Text(settings.chosen.detail).font(.subheadline).foregroundStyle(Theme.dim)
                }
                .proSheet($wanted)
                Card("Learning") {
                    let goal = model.learn.dailyGoal
                    Count(title: "\(goal) lesson\(goal == 1 ? "" : "s") a day", value: Binding(
                        get: { model.learn.dailyGoal }, set: { new in model.learning { $0.dailyGoal = new } }), range: 1...20)
                    Toggle("Daily reminder", isOn: Binding(get: { settings.remindAt != nil }, set: { settings.remind(at: $0 ? 19 * 60 : nil) }))
                        .fontWeight(.medium).tint(Theme.accent).frame(minHeight: 44)
                    if let minute = settings.remindAt {
                        DatePicker("Remind me at", selection: Binding(
                            get: { Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date()) ?? Date() },
                            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); settings.remind(at: c.hour! * 60 + c.minute!) }),
                                   displayedComponents: .hourAndMinute)
                        Text("Skipped on days you've met your goal. It stops if you don't open Holdfast for a week.").font(.subheadline).foregroundStyle(Theme.dim)
                    }
                    if settings.reminderRefused {
                        Text("Notifications are off for Holdfast. Turn them on in your iPhone's Settings, then try again.").font(.subheadline).foregroundStyle(Theme.signal)
                    }
                }
                Card("Friends") {
                    SpecRow(title: "Sharing your numbers", value: social.phase == .on ? "On" : "Off")
                    BigButton(title: social.phase == .on ? "See friends or stop sharing" : "Set up friends", prominent: false) {
                        model.tab = .friends
                        model.showsSettings = false
                    }
                }
                Card("Permissions") {
                    Text("Camera, motion and notifications are in your iPhone's Settings.").foregroundStyle(Theme.dim)
                    BigButton(title: "Open iPhone Settings", icon: "arrow.up.right", prominent: false) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                Card("About") {
                    BigButton(title: "Privacy policy", icon: "arrow.up.right", prominent: false) { openURL(Pages.privacy) }
                    BigButton(title: "Get help", icon: "arrow.up.right", prominent: false) { openURL(Pages.support) }
                }
                Card { SpecRow(title: "Holdfast", value: "Build \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?")") }
            }
            .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { model.showsSettings = false }.fontWeight(.semibold) } }
        }
    }

    private var profile: some View {
        Card("Profile") {
            HStack(spacing: 14) {
                Avatar(icon: settings.profile.icon, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(settings.profile.shownName).font(.title2.weight(.semibold)).tracking(-0.4).lineLimit(1)
                    Text(store.plan.isPro ? "\(model.learn.rank.name), \(model.learn.points) points" : "Free plan").font(.subheadline).foregroundStyle(Theme.dim)
                }
            }
            .accessibilityElement(children: .combine)
            TextField("Your name", text: $settings.profile.name, prompt: Text("Your name").foregroundColor(Theme.dim))
                .textContentType(.givenName).autocorrectionDisabled().submitLabel(.done)
                .padding(.horizontal, 14).frame(minHeight: 54).field()
                .accessibilityIdentifier("profile name")
            Matrix(columns: 6) {
                ForEach(Profile.icons, id: \.self) { icon in
                    let on = settings.profile.icon == icon
                    Button { settings.profile.icon = icon } label: {
                        Image(systemName: icon).font(.title3).frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(on ? Theme.onAccent : Theme.text)
                            .background(on ? Theme.accent : Theme.ink)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            Text("This stays on your phone. Friends see your Game Center name.").font(.subheadline).foregroundStyle(Theme.dim)
        }
    }
}

/// The same pages as on the App Store.
enum Pages {
    private static let all = URL(string: "https://github.com/dg21032/screen-time-app-locker-for-testflight/blob/main")!
    static let privacy = all.appending(path: "PRIVACY.md"), support = all.appending(path: "SUPPORT.md")
    /// Apple's standard terms, which apply to every app without its own.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

struct Avatar: View {
    let icon: String
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: icon).font(.system(size: size * 0.45, weight: .medium)).foregroundStyle(Theme.onAccent)
            .frame(width: size, height: size).background(Theme.accent, in: Theme.shape).accessibilityHidden(true)
    }
}

extension Look {
    var label: String { rawValue.capitalized }
    var detail: String {
        switch self {
        case .automatic: "Light in the morning, warm from noon and dark from 6 PM. It changes when you open Holdfast."
        case .light: "Bright and clean, for daytime."
        case .afternoon: "Warm paper and terracotta, easier on the eyes."
        case .dark: "Deep green, for the evening or all day."
        }
    }
}

extension View {
    /// The gear in the corner of every tab.
    func settingsButton() -> some View {
        toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { Model.shared.showsSettings = true }
            }
        }
    }
}
