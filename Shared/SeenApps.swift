import Foundation
import ManagedSettings

/// The app only gets opaque tokens for blocked apps, so it can't tell which one to return to.
/// The lock screen extension does know, and leaves a link here each time it's shown.
enum SeenApps {
    private struct Entry: Codable {
        var app: ApplicationToken?
        var web: WebDomainToken?
        var link: String?
        var at: Date
    }

    private static let url = Engine.directory.appendingPathComponent("seen.json")

    private static func read() -> [Entry] {
        (try? JSONDecoder().decode([Entry].self, from: Data(contentsOf: url))) ?? []
    }

    static func record(_ application: Application) {
        guard let token = application.token else { return }
        save(Entry(app: token, link: application.bundleIdentifier.flatMap { links[$0] }, at: Date())) { $0.app == token }
    }

    static func record(_ domain: WebDomain) {
        guard let token = domain.token else { return }
        save(Entry(web: token, link: domain.domain.map { "https://\($0)" }, at: Date())) { $0.web == token }
    }

    private static func save(_ entry: Entry, replacing same: (Entry) -> Bool) {
        let entries = [entry] + read().filter { !same($0) }.prefix(99)
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    static func link(for target: ShieldTarget) -> String? {
        let entries = read()
        switch target {
        case .app(let t): return entries.first { $0.app == t }?.link
        case .web(let t): return entries.first { $0.web == t }?.link
        // A category doesn't say which app was open. It's the one shown last.
        case .category: return entries.first { $0.at > Date() - 300 }?.link
        }
    }

    private static let links = [
        "com.burbn.instagram": "instagram://",
        "com.burbn.barcelona": "barcelona://",
        "com.zhiliaoapp.musically": "snssdk1233://",
        "com.google.ios.youtube": "youtube://",
        "com.atebits.Tweetie2": "twitter://",
        "com.facebook.Facebook": "fb://",
        "com.facebook.Messenger": "fb-messenger://",
        "com.toyopagroup.picaboo": "snapchat://",
        "com.reddit.Reddit": "reddit://",
        "net.whatsapp.WhatsApp": "whatsapp://",
        "ph.telegra.Telegraph": "tg://",
        "com.hammerandchisel.discord": "discord://",
        "com.netflix.Netflix": "nflx://",
        "com.spotify.client": "spotify://",
        "com.linkedin.LinkedIn": "linkedin://",
        "pinterest": "pinterest://",
        "tv.twitch": "twitch://",
        "com.google.chrome.ios": "googlechrome://",
        "com.cardify.tinder": "tinder://",
    ]
}
