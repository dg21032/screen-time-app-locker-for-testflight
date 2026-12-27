import SwiftUI

/// How much space a page really has. Layouts go by this and never by the device or its orientation, because an
/// iPhone Duo changes size as it opens, closes and shares its screen.
struct Room: Equatable {
    var width: CGFloat = 0
    /// Where an upright fold crosses the page, even while it's flat.
    var fold: CGFloat?
    /// Where a sideways fold ends, while the phone is bent like a laptop.
    var tableTop: CGFloat?

    var isWide: Bool { width >= Self.wide }
    static let wide: CGFloat = 660

    static func read(_ proxy: GeometryProxy) -> Room {
        var room = Room(width: proxy.size.width.rounded())
        if #available(iOS 27.1, *) {
            let folds = proxy.reservedRegions(kind: .division, options: .includeInactive)
            room.fold = folds.first { $0.frame.height > $0.frame.width }?.frame.midX.rounded()
            room.tableTop = folds.first { $0.isActive && $0.frame.width > $0.frame.height }?.frame.maxY.rounded()
        }
        return room
    }

    /// Where the right half starts being the right half: the fold if it's near the middle, or else the middle.
    var middle: CGFloat {
        guard let fold, abs(fold - width / 2) < width * 0.15 else { return width / 2 }
        return fold
    }
}

extension View {
    func measures(_ room: Binding<Room>) -> some View {
        onGeometryChange(for: Room.self) { Room.read($0) } action: { room.wrappedValue = $0 }
    }
    /// In a wide `Spread`, this and everything after it goes on the right.
    func startsRightSide() -> some View { layoutValue(key: StartsRight.self, value: true) }
}

private struct StartsRight: LayoutValueKey { static let defaultValue = false }

/// A stack that becomes two columns, split at the fold, when there's room. It's one layout for both, so nothing you've
/// typed or started is lost when the phone opens or closes.
struct Spread<Content: View>: View {
    var spacing: CGFloat = 0
    /// Splits by height when nothing says where the right side starts. Otherwise it stays one readable column.
    var balances = true
    @ViewBuilder let content: Content
    @State private var room = Room()

    var body: some View {
        Columns(spacing: spacing, balances: balances, middle: room.isWide ? room.middle : nil) { content }
            .frame(maxWidth: .infinity)
            .measures($room)
    }
}

private struct Columns: Layout {
    let spacing: CGFloat, balances: Bool
    /// nil for one column.
    let middle: CGFloat?
    static let gap: CGFloat = 36
    static let readable: CGFloat = 620

    /// Remembers the split, so a card that grows doesn't throw another one across the page.
    struct Cache { var count = -1, split = 0 }
    func makeCache(subviews: Subviews) -> Cache { Cache() }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { if cache.count != subviews.count { cache = Cache() } }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(width, subviews, &cache).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        for (view, f) in zip(subviews, frames(bounds.width, subviews, &cache)) {
            view.place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), proposal: .init(width: f.width, height: nil))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) -> [CGRect] {
        let views = Array(subviews) // slices of SwiftUI's own collection aren't safe to walk
        guard let middle, width.isFinite, middle + Self.gap / 2 < width else { return column(views[...], x: 0, width: width) }
        let left = max(0, middle - Self.gap / 2), right = width - middle - Self.gap / 2
        if let marked = views.firstIndex(where: { $0[StartsRight.self] }) {
            return column(views[..<marked], x: 0, width: left) + column(views[marked...], x: middle + Self.gap / 2, width: right)
        }
        guard balances else {
            let narrow = min(width, Self.readable)
            return column(views[...], x: (width - narrow) / 2, width: narrow)
        }
        if cache.count != views.count {
            let heights = views.map { $0.sizeThatFits(.init(width: left, height: nil)).height }
            let total = heights.reduce(0, +)
            var above: CGFloat = 0, best = (split: views.count, height: total)
            for (i, height) in heights.enumerated() {
                above += height
                if max(above, total - above) < best.height { best = (i + 1, max(above, total - above)) }
            }
            cache = Cache(count: views.count, split: best.split)
        }
        return column(views[..<cache.split], x: 0, width: left) + column(views[cache.split...], x: middle + Self.gap / 2, width: right)
    }

    private func column(_ views: ArraySlice<LayoutSubview>, x: CGFloat, width: CGFloat) -> [CGRect] {
        var y: CGFloat = 0
        return views.map { view in
            let height = view.sizeThatFits(.init(width: width, height: nil)).height
            defer { y += height + spacing }
            return CGRect(x: x, y: y, width: width, height: height)
        }
    }
}
