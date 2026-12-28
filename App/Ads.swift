import SwiftUI
#if canImport(GoogleMobileAds)
import GoogleMobileAds
import UIKit
import UserMessagingPlatform

/// Video ads someone chooses to watch. Google's code starts only when the first one is asked for, so people who never
/// watch any share nothing with it. Ads aren't personalised, and Holdfast tells Google nothing about locks or lessons.
@MainActor
final class Ads: NSObject, FullScreenContentDelegate {
    static let shared = Ads()
    static let available = true
    /// Lets a build leave out ads as a way to open a lock.
    static let openLocks = Bundle.main.object(forInfoDictionaryKey: "AdLocks") as? String != "NO"
    enum Problem: Error { case unavailable, busy }

    private static let unit = Bundle.main.object(forInfoDictionaryKey: "AdUnit") as? String ?? ""
    /// Google's own test ads need no account and no consent form.
    private static let isTest = unit.hasPrefix("ca-app-pub-3940256099942544")
    private var started = false
    private var showing: RewardedAd?
    private var earned = false
    private var ended: CheckedContinuation<Bool, Error>?

    /// Shows one ad. True if it was watched to the end.
    func watch() async throws -> Bool {
        #if DEBUG
        if Engine.isDemo {
            if ProcessInfo.processInfo.arguments.contains("-noads") { throw Problem.unavailable }
            try await Task.sleep(for: .seconds(1))
            return true
        }
        #endif
        guard showing == nil else { throw Problem.busy }
        try await prepare()
        let request = Request(), extras = Extras()
        extras.additionalParameters = ["npa": "1"]
        request.register(extras)
        let ad = try await RewardedAd.load(with: Self.unit, request: request)
        try Task.checkCancellation() // they left while it loaded
        guard UIApplication.shared.applicationState == .active else { throw Problem.unavailable }
        ad.fullScreenContentDelegate = self
        (showing, earned) = (ad, false)
        return try await withCheckedThrowingContinuation { continuation in
            ended = continuation
            ad.present(from: Self.top) { [weak self] in self?.earned = true }
        }
    }

    private func prepare() async throws {
        if !Self.isTest {
            // Some countries need a yes or no before any ad. Google decides where, from the form in the AdMob account.
            try? await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            try? await ConsentForm.loadAndPresentIfRequired(from: Self.top)
            guard ConsentInformation.shared.canRequestAds else { throw Problem.unavailable }
        }
        guard !started else { return }
        let settings = MobileAds.shared.requestConfiguration
        settings.maxAdContentRating = .parentalGuidance
        settings.setPublisherFirstPartyIDEnabled(false)
        _ = await MobileAds.shared.start()
        started = true
    }

    private func finish(_ result: Result<Bool, Error>) {
        let waiting = ended
        (ended, showing) = (nil, nil)
        waiting?.resume(with: result)
    }
    func adDidDismissFullScreenContent(_ ad: FullScreenPresentingAd) { finish(.success(earned)) }
    func ad(_ ad: FullScreenPresentingAd, didFailToPresentFullScreenContentWithError error: Error) { finish(.failure(error)) }

    private static var top: UIViewController? {
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

#else
/// Stands in when the app is built without ads.
@MainActor
final class Ads {
    static let shared = Ads()
    static let available = false, openLocks = false
    enum Problem: Error { case unavailable }
    func watch() async throws -> Bool { throw Problem.unavailable }
}
#endif

/// Opens a lock after a number of ads.
struct AdStage: View {
    let goal: Int
    let swap: () -> Void
    let done: () -> Void
    @State private var watched = 0
    @State private var watching: Task<Void, Never>?
    @State private var note: String?
    @State private var failed = !Ads.available

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if failed {
                SwapOffer(reason: Ads.available ? "There's no ad to show right now." : "This version of Holdfast has no ads.", swap: swap).padding(-16)
                if Ads.available { BigButton(title: "Try again", prominent: false, action: watch) }
            } else {
                Pips(filled: watched, total: goal, color: Theme.signal)
                Text("\(watched) of \(goal) ads").font(.system(size: 44, weight: .semibold)).tracking(-1.4).monospacedDigit().accessibilityIdentifier("ads")
                Text(note ?? "Each one counts when it plays to the end. Tapping an ad can take you out of Holdfast, and that cancels this.").foregroundStyle(Theme.dim)
                if watched >= goal {
                    NextButton(title: "Continue", action: done)
                } else {
                    NextButton(title: watching != nil ? "Loading an ad" : watched == 0 ? "Watch the first ad" : "Watch the next ad", action: watch)
                        .disabled(watching != nil).accessibilityIdentifier("watch")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16).padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
        .onDisappear { watching?.cancel() }
    }

    private func watch() {
        guard watching == nil else { return }
        (note, failed) = (nil, false)
        watching = Task {
            do {
                if try await Ads.shared.watch() { watched += 1 } else { note = "That one closed early, so it doesn't count." }
            } catch { if !Task.isCancelled { failed = true } }
            watching = nil
        }
    }
}
