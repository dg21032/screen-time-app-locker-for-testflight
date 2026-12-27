import GameKit
import LockCore
import SwiftUI

struct Friend: Identifiable, Equatable {
    let id, name: String
    let points: Int
    let stats: FriendStats
}

/// Shares your numbers through a Game Center leaderboard and reads your friends' from it.
/// Off until someone connects.
@MainActor
final class Friends: ObservableObject {
    static let shared = Friends()
    enum Phase: Equatable { case off, connecting, on, needsSignIn }

    @Published private(set) var phase = Phase.off
    @Published private(set) var friends: [Friend] = []
    @Published private(set) var problem: String?
    @Published private(set) var loaded = false

    private static let board = (Bundle.main.bundleIdentifier ?? "") + ".points"
    private let defaults = UserDefaults.standard
    private var sharing: Bool {
        get { defaults.bool(forKey: "sharesStats") }
        set { defaults.set(newValue, forKey: "sharesStats") }
    }
    private var asked = false
    private var sending = false, changedAgain = false
    private var lastSent: [Int] = []

    /// Reconnects quietly when the app opens.
    func resume() {
        guard sharing, phase == .off, !Engine.isDemo else { return }
        start()
    }

    func connect() {
        guard !Engine.isDemo else { return }
        (sharing, asked, problem) = (true, true, nil)
        if GKLocalPlayer.local.isAuthenticated { ready() } else { start() }
    }

    private func start() {
        phase = .connecting
        GKLocalPlayer.local.authenticateHandler = { controller, _ in
            Task { @MainActor in Friends.shared.answered(controller) }
        }
    }

    private func answered(_ controller: UIViewController?) {
        guard sharing else { return }
        if GKLocalPlayer.local.isAuthenticated { return ready() }
        // Never interrupt a challenge, or someone who didn't just ask for this.
        if let controller, asked, Model.shared.wait == nil, let top = Self.top { asked = false; top.present(controller, animated: true) }
        else { phase = .needsSignIn }
    }

    private func ready() {
        phase = .on
        changed()
        Task { await load() }
    }

    func stop() {
        (sharing, phase, friends, loaded, lastSent) = (false, .off, [], false, [])
        // Replaces your numbers with one that Holdfast ignores, so you drop off friends' lists.
        Task { try? await GKLeaderboard.submitScore(0, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [Self.board]) }
    }

    /// Call after anything that could change your numbers. Sends them only if they did.
    func changed() {
        guard sharing, phase == .on, !Engine.isDemo else { return }
        if sending { changedAgain = true; return }
        let model = Model.shared, now = Date()
        let stats = FriendStats(state: model.state, learn: model.learn, now: now, calendar: .current)
        let next = [model.learn.points, stats.packed]
        guard next != lastSent else { return }
        sending = true
        // You usually leave for another app right after an open.
        let background = UIApplication.shared.beginBackgroundTask()
        Task {
            do {
                try await GKLeaderboard.submitScore(next[0], context: next[1], player: GKLocalPlayer.local, leaderboardIDs: [Self.board])
                lastSent = sharing ? next : []
            } catch { problem = "Your numbers couldn't be sent. They'll go out next time you open Holdfast." }
            sending = false
            UIApplication.shared.endBackgroundTask(background)
            if changedAgain { changedAgain = false; changed() }
        }
    }

    func load() async {
        guard phase == .on, !Engine.isDemo else { return }
        do {
            guard let board = try await GKLeaderboard.loadLeaderboards(IDs: [Self.board]).first else {
                problem = "Friends aren't ready on Apple's side yet. Try again later."
                return
            }
            let (_, entries, _) = try await board.loadEntries(for: .friendsOnly, timeScope: .allTime, range: NSRange(location: 1, length: 100))
            guard phase == .on else { return }
            let me = GKLocalPlayer.local.gamePlayerID
            friends = entries.filter { $0.player.gamePlayerID != me }.compactMap { e in
                FriendStats(packed: e.context).map { Friend(id: e.player.gamePlayerID, name: e.player.displayName, points: e.score, stats: $0) }
            }
            .sorted { ($0.stats.day, $0.points) > ($1.stats.day, $1.points) }
            (loaded, problem) = (true, nil)
        } catch { problem = "Your friends couldn't be loaded. Check your connection and try again." }
    }

    func invite() {
        guard let top = Self.top else { return }
        do { try GKLocalPlayer.local.presentFriendRequestCreator(from: top) } catch {
            problem = "Invites can't be opened here. Add friends in Settings under Game Center."
        }
    }

    private static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var top = scenes.compactMap(\.keyWindow).first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    #if DEBUG
    func showSample() {
        let day = FriendStats.day(Date(), calendar: .current)
        friends = [Friend(id: "1", name: "Maya", points: 410, stats: .init(day: day, opened: 2, walkedAway: 6, opensLeft: 4, badges: 9, courses: 2, lessons: 31)),
                   Friend(id: "2", name: "Theo", points: 60, stats: .init(day: day - 1, opened: 5, walkedAway: 1, opensLeft: 0, badges: 3, courses: 0, lessons: 6))]
        (phase, loaded) = (.on, true)
    }
    #endif
}

// MARK: Screens

struct FriendsTab: View {
    @EnvironmentObject private var model: Model
    @ObservedObject private var social = Friends.shared
    @State private var stopping = false

    var body: some View {
        NavigationStack {
            PageBody {
                switch social.phase {
                case .on: connected
                case .connecting: Card { HStack(spacing: 12) { ProgressView(); Text("Connecting to Game Center") } }
                case .off, .needsSignIn: intro
                }
            }
            .refreshable { await social.load() }
            .navigationTitle("Friends")
            .settingsButton()
        }
        .task(id: social.phase) { await social.load() }
        .confirmationDialog("Stop sharing?", isPresented: $stopping, titleVisibility: .visible) {
            Button("Stop sharing", role: .destructive) { social.stop() }
        } message: { Text("Your numbers disappear from your friends' lists, and you won't see theirs.") }
    }

    @ViewBuilder private var intro: some View {
        Card {
            Text("Hold each other to it").font(.title2.weight(.semibold)).tracking(-0.4)
            Text("See how your friends are doing, and let them see you. It uses Game Center, so there's no new account.").foregroundStyle(Theme.dim)
            BigButton(title: "Connect Game Center") { social.connect() }
            if social.phase == .needsSignIn {
                Text("Sign in to Game Center in your iPhone's Settings, then tap Connect again.").font(.subheadline).foregroundStyle(Theme.signal)
            }
        }
        Card("What friends see") {
            Text("Opens, walk-aways and opens left for the day. Points, badges, courses and lessons in total.")
            Text("Never which apps you lock or what you learn. The numbers sit on a Game Center leaderboard under your Game Center name, where other Holdfast users could look them up too.")
                .font(.subheadline).foregroundStyle(Theme.dim)
        }
    }

    @ViewBuilder private var connected: some View {
        let now = Date(), mine = FriendStats(state: model.state, learn: model.learn, now: now, calendar: .current)
        if let problem = social.problem { Card { Text(problem).font(.subheadline).foregroundStyle(Theme.signal) } }
        FriendCard(name: AppSettings.shared.profile.shownName, icon: AppSettings.shared.profile.icon, points: model.learn.points, stats: mine, now: now)
        ForEach(social.friends) { FriendCard(name: $0.name, points: $0.points, stats: $0.stats, now: now) }
        Card {
            if social.loaded, social.friends.isEmpty {
                Text("No friends here yet").fontWeight(.medium)
                Text("They show up once you're friends in Game Center and they've connected it in Holdfast too.").font(.subheadline).foregroundStyle(Theme.dim)
            }
            BigButton(title: "Add a friend", icon: "plus", prominent: social.friends.isEmpty) { social.invite() }
            ShareLink(item: "My day on Holdfast: opened \(mine.opened), walked away \(mine.walkedAway), \(mine.opensLeft) opens left. \(mine.badges) badges and \(mine.courses) courses so far.") {
                Text("Send my numbers as a message").fontWeight(.medium).foregroundStyle(Theme.mint).frame(minHeight: 44)
            }
            Button("Stop sharing") { stopping = true }.foregroundStyle(Theme.dim).frame(minHeight: 44)
        }
    }
}

private struct FriendCard: View {
    let name: String
    /// Only for you: friends get their first letter.
    var icon: String?
    let points: Int, stats: FriendStats, now: Date

    var body: some View {
        let age = stats.age(now: now, calendar: .current)
        Card {
            HStack(spacing: 12) {
                if let icon { Avatar(icon: icon) } else {
                    Text(name.prefix(1).uppercased()).font(.headline).frame(width: 36, height: 36)
                        .background(Theme.fill, in: Theme.shape).accessibilityHidden(true)
                }
                Text(name).font(.title2.weight(.semibold)).tracking(-0.4).lineLimit(1)
                Spacer(minLength: 0)
                Text(age == 0 ? "Today" : age == 1 ? "Yesterday" : "\(age) days ago").font(.subheadline).foregroundStyle(Theme.dim)
            }
            Matrix(columns: 3) {
                StatCell(value: stats.opened, label: "Opened")
                StatCell(value: stats.walkedAway, label: "Walked away")
                StatCell(value: stats.opensLeft, label: "Opens left")
            }
            .opacity(age == 0 ? 1 : 0.6)
            SpecRow(title: "Badges", value: "\(stats.badges) of \(Achievement.allCases.count)")
            SpecRow(title: "Courses finished", value: "\(stats.courses) of \(Catalog.courses.count)")
            SpecRow(title: "Lessons", value: "\(stats.lessons)")
            SpecRow(title: "Points", value: "\(points)")
        }
    }
}
