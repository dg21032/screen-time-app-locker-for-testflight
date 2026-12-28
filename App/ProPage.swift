import LockCore
import StoreKit
import SwiftUI

extension ProFeature {
    var title: String {
        switch self {
        case .locks: "Lock as much as you want"
        case .topics: "Pick what you learn"
        case .uploads: "Upload all your notes"
        case .achievements: "See your achievements"
        case .notebook: "Keep every lesson"
        case .asking: "Ask as much as you like"
        case .moves: "Squats and push-ups"
        case .looks: "More looks"
        }
    }
    var detail: String {
        switch self {
        case .locks: "Any number of apps, categories and websites"
        case .topics: "Every topic and course, up to Expert"
        case .uploads: Ads.available ? "No daily limit and no ads" : "No daily limit"
        case .achievements: "Ranks, streaks and \(Achievement.allCases.count) badges"
        case .notebook: "Your full notebook, with reviews so it sticks"
        case .asking: "Unlimited questions about your lessons"
        case .moves: "The camera counts them. Video is never saved"
        case .looks: "Afternoon, and one that follows the day"
        }
    }
    var icon: String {
        switch self {
        case .locks: "lock.fill"
        case .topics: "book.fill"
        case .uploads: "doc.fill"
        case .achievements: "rosette"
        case .notebook: "book.closed.fill"
        case .asking: "text.bubble.fill"
        case .moves: "figure.strengthtraining.traditional"
        case .looks: "paintbrush.fill"
        }
    }
}

extension View {
    /// Opens the Pro page whenever something asks for it.
    func proSheet(_ feature: Binding<ProFeature?>) -> some View { sheet(item: feature) { ProPage(reason: $0) } }
}

/// What Pro adds and costs. What brought someone here comes first.
struct ProPage: View {
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let reason: ProFeature
    @State private var picked: String?
    @State private var redeeming = false

    private var offer: Store.Offer? { store.offers.first { $0.id == picked } ?? store.offers.first }

    var body: some View {
        NavigationStack {
            PageBody {
                VStack(alignment: .leading, spacing: 12) {
                    BoltMark(slid: 1, posts: Theme.accent, bar: Theme.signal).frame(width: 64, height: 64)
                    Text(reason.title).font(.largeTitle.weight(.semibold)).tracking(-1).fixedSize(horizontal: false, vertical: true)
                    Text("\(reason.detail). That's part of Holdfast Pro.").foregroundStyle(Theme.dim)
                }
                .padding(.bottom, 22)
                Card("Everything in Pro") {
                    ForEach([reason] + ProFeature.allCases.filter { $0 != reason }) { feature in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: feature.icon).foregroundStyle(Theme.mint).frame(width: 26).padding(.top, 2).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(feature.title).fontWeight(.medium)
                                Text(feature.detail).font(.subheadline).foregroundStyle(Theme.dim)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Card {
                    Text("Focus sessions, Friends, your screen time and getting out of a lock are always free.").font(.subheadline).foregroundStyle(Theme.dim)
                    BigButton(title: "Restore purchases", prominent: false) { Task { await store.restore() } }
                    BigButton(title: "Redeem a code", prominent: false) { redeeming = true }
                    BigButton(title: "Terms of use", icon: "arrow.up.right", prominent: false) { openURL(Pages.terms) }
                    BigButton(title: "Privacy policy", icon: "arrow.up.right", prominent: false) { openURL(Pages.privacy) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { buyBar }
            .navigationTitle("Holdfast Pro").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not now", systemImage: "xmark") { dismiss() } } }
        }
        .foregroundStyle(Theme.text).tint(Theme.text)
        .task { store.problem = nil; await store.loadOffers() }
        .offerCodeRedemption(isPresented: $redeeming) { _ in Task { await store.refresh() } }
        .onChange(of: store.plan.isPro) { _, isPro in if isPro { dismiss() } }
    }

    private var buyBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.offers.isEmpty {
                HStack(spacing: 12) {
                    if store.loading { ProgressView() }
                    Text(store.loading ? "Getting prices" : "Prices couldn't be loaded. Check your connection.").font(.subheadline)
                }
                if !store.loading { BigButton(title: "Try again") { Task { await store.loadOffers() } } }
            } else if let offer {
                Matrix(columns: store.offers.count) { ForEach(store.offers) { option($0, on: $0 == offer) } }.dynamicTypeSize(...DynamicTypeSize.xxLarge)
                BigButton(title: store.buying ? "One moment" : offer.trialDays.map { "Start \($0) free days" } ?? "Get Pro") { Task { await store.buy(offer) } }
                    .disabled(store.buying).accessibilityIdentifier("buy")
                Text(terms(offer)).font(.footnote).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            if let problem = store.problem { Text(problem).font(.subheadline).foregroundStyle(Theme.signal) }
        }
        .padding(16).background(Theme.ink).overlay(alignment: .top) { Line() }
    }

    private func option(_ offer: Store.Offer, on: Bool) -> some View {
        Button { picked = offer.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(offer.isYearly ? "Yearly" : "Monthly").font(.subheadline.weight(.medium))
                Text(offer.price).font(.title2.weight(.semibold)).tracking(-0.4)
                Text(offer.monthly.map { "\($0) a month" + (offer.saving.map { ", save \($0)%" } ?? "") } ?? "Billed every month").font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(on ? Theme.onAccent : Theme.text).background(on ? Theme.accent : Theme.ink)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func terms(_ offer: Store.Offer) -> String {
        let price = "\(offer.price) a \(offer.isYearly ? "year" : "month")"
        return (offer.trialDays.map { "Free for \($0) days, then \(price)" } ?? price) + ". It renews by itself until you cancel. Cancel in your Apple account at least a day before."
    }
}

/// Stands where something from Pro would be.
struct ProCard: View {
    let title: String, text: String, feature: ProFeature
    @State private var wanted: ProFeature?
    var body: some View {
        Card {
            Text(title).font(.title3.weight(.semibold)).tracking(-0.2)
            Text(text).foregroundStyle(Theme.dim)
            BigButton(title: "See Holdfast Pro", prominent: false) { wanted = feature }
        }
        .proSheet($wanted)
    }
}

/// In Settings: what you have, and how to change it.
struct PlanCard: View {
    @ObservedObject private var store = Store.shared
    @State private var wanted: ProFeature?
    @State private var managing = false

    var body: some View {
        Card("Your plan") {
            SpecRow(title: "Holdfast", value: store.plan.isPro ? "Pro" : "Free")
            switch store.access {
            case .free: BigButton(title: "See Holdfast Pro") { wanted = .locks }
            case .early: note("You had Holdfast before Pro existed, so it's yours for good.")
            case .life: note("Yours for life.")
            case .tester: note("On because you're testing Holdfast.")
            case .subscriber(let until):
                if let until { note("Paid until \(until.formatted(date: .abbreviated, time: .omitted)).") }
                BigButton(title: "Manage subscription", prominent: false) { managing = true }
            }
            if store.canSwitch {
                Toggle("Pro (testers only)", isOn: Binding(get: { store.testerPro }, set: store.setTesterPro)).fontWeight(.medium).tint(Theme.accent).frame(minHeight: 44)
                Text("Last times a lock shut again (testers only)").fontWeight(.medium)
                note(Engine.relocks.isEmpty ? "None yet" : Engine.relocks.joined(separator: "\n"))
                Text("What iOS did in the background (testers only)").fontWeight(.medium)
                note((["iOS \(UIDevice.current.systemVersion)"] + Engine.traces).joined(separator: "\n"))
            }
        }
        .proSheet($wanted)
        .manageSubscriptionsSheet(isPresented: $managing)
    }
    private func note(_ text: String) -> some View { Text(text).font(.subheadline).foregroundStyle(Theme.dim) }
}
