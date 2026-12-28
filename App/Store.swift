import LockCore
import StoreKit
import SwiftUI

/// Who has Pro, and buying it. Apple's signed records decide; the saved answer only avoids a flash of the free app at launch.
@MainActor
final class Store: ObservableObject {
    static let shared = Store()

    enum Access: Equatable {
        case free, early, life, tester
        case subscriber(until: Date?)
    }
    struct Offer: Identifiable, Equatable {
        let id: String, price: String, isYearly: Bool
        /// What a year comes to each month, and how much less that is than paying monthly.
        var monthly: String?, saving: Int?
        /// Free days this person can still get.
        var trialDays: Int?
    }
    enum Problem: LocalizedError {
        case unverified
        var errorDescription: String? { "Apple couldn't confirm that purchase. Try Restore purchases." }
    }

    private static let base = (Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? "").replacingOccurrences(of: "group.", with: "")
    static let yearly = "\(base).pro.yearly", monthly = "\(base).pro.monthly"
    /// Never sold in the app. It's what a lifetime code unlocks.
    static let life = "\(base).pro.life"

    @Published private(set) var access: Access = UserDefaults.standard.bool(forKey: "pro") ? .subscriber(until: nil) : .free {
        didSet { UserDefaults.standard.set(access != .free, forKey: "pro") }
    }
    @Published private(set) var offers: [Offer] = []
    @Published private(set) var loading = false
    @Published private(set) var buying = false
    @Published var problem: String?
    /// TestFlight builds can switch Pro on and off, because there's nothing to buy yet.
    @Published private(set) var canSwitch = false
    @Published private(set) var testerPro = UserDefaults.standard.object(forKey: "testerPro") as? Bool ?? true

    var plan: Plan { Plan(isPro: access != .free) }
    private var products: [Product] = []
    private var updates: Task<Void, Never>?

    func start() {
        #if DEBUG
        if Engine.isDemo {
            access = ProcessInfo.processInfo.arguments.contains("-free") ? .free : .early
            offers = Self.samples
            return
        }
        #endif
        guard updates == nil else { return }
        updates = Task {
            for await update in Transaction.updates {
                if case .verified(let bought) = update { await bought.finish() }
                await refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        guard !Engine.isDemo else { return }
        var found = Access.free
        for await record in Transaction.currentEntitlements {
            guard case .verified(let owned) = record, owned.revocationDate == nil else { continue }
            if owned.productID == Self.life { found = .life; break }
            if owned.productID == Self.yearly || owned.productID == Self.monthly { found = .subscriber(until: owned.expirationDate) }
        }
        if found == .free, await wasEarly() { found = .early }
        if found == .free, await isTester() {
            if !canSwitch { Troubles.shared.start() }
            canSwitch = true
            if testerPro { found = .tester }
        }
        if access != found { access = found }
    }

    private func wasEarly() async -> Bool {
        if UserDefaults.standard.bool(forKey: "early") { return true }
        guard case .verified(let app)? = try? await AppTransaction.shared, app.environment == .production,
              Plan.hadItBefore(firstBuild: app.originalAppVersion) else { return false }
        UserDefaults.standard.set(true, forKey: "early")
        return true
    }
    /// The switch is only in builds made for TestFlight, and never works for someone who got the app from the App Store.
    private func isTester() async -> Bool {
        guard Bundle.main.object(forInfoDictionaryKey: "TesterSwitch") as? String == "YES",
              case .verified(let app)? = try? await AppTransaction.shared else { return false }
        return app.environment != .production
    }
    func setTesterPro(_ on: Bool) {
        testerPro = on
        UserDefaults.standard.set(on, forKey: "testerPro")
        access = on ? .tester : .free
        Task { await refresh() }
    }

    // MARK: Buying

    func loadOffers() async {
        guard offers.isEmpty, !loading, !Engine.isDemo else { return }
        loading = true
        defer { loading = false }
        products = (try? await Product.products(for: [Self.yearly, Self.monthly])) ?? []
        let monthly = products.first { $0.id == Self.monthly }
        var made: [Offer] = []
        for product in products.sorted(by: { $0.price > $1.price }) {
            var offer = Offer(id: product.id, price: product.displayPrice, isYearly: product.id == Self.yearly)
            if offer.isYearly {
                offer.monthly = (product.price / 12).formatted(product.priceFormatStyle)
                if let monthly, monthly.price > 0 {
                    offer.saving = Int((1 - NSDecimalNumber(decimal: product.price / (monthly.price * 12)).doubleValue) * 100)
                }
            }
            if let plan = product.subscription, let trial = plan.introductoryOffer, trial.paymentMode == .freeTrial, await plan.isEligibleForIntroOffer {
                let days: [Product.SubscriptionPeriod.Unit: Int] = [.day: 1, .week: 7, .month: 30, .year: 365]
                offer.trialDays = trial.period.value * (days[trial.period.unit] ?? 1)
            }
            made.append(offer)
        }
        offers = made
    }

    func buy(_ offer: Offer) async {
        #if DEBUG
        if Engine.isDemo { access = .subscriber(until: nil); return }
        #endif
        guard !buying, let product = products.first(where: { $0.id == offer.id }) else { return }
        (buying, problem) = (true, nil)
        defer { buying = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let bought)): await bought.finish(); await refresh()
            case .success(.unverified): throw Problem.unverified
            case .pending: problem = "This is waiting for approval. Pro turns on by itself once it's approved."
            case .userCancelled: break
            @unknown default: break
            }
        } catch { problem = error.localizedDescription }
    }

    func restore() async {
        problem = nil
        do { try await AppStore.sync() } catch { return } // they closed Apple's sign-in
        await refresh()
        if !plan.isPro { problem = "There's no Pro purchase on this Apple account." }
    }

    #if DEBUG
    private static let samples = [Offer(id: yearly, price: "$39.99", isYearly: true, monthly: "$3.33", saving: 44, trialDays: 7),
                                  Offer(id: monthly, price: "$5.99", isYearly: false, trialDays: 7)]
    #endif
}
