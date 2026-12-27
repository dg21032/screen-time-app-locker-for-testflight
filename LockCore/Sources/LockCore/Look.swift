import Foundation

/// How Holdfast looks. `automatic` follows the time of day.
public enum Look: String, Codable, CaseIterable, Sendable {
    case automatic, light, afternoon, dark

    /// The look to show right now, never `automatic`.
    public func resolved(at date: Date, calendar: Calendar) -> Look {
        guard self == .automatic else { return self }
        switch calendar.component(.hour, from: date) {
        case 6..<12: return .light
        case 12..<18: return .afternoon
        default: return .dark
        }
    }

    public var palette: Palette {
        switch self {
        case .light: .light
        case .afternoon: .afternoon
        case .dark, .automatic: .dark
        }
    }
}

/// Colours as 0xRRGGBB, shared by the app and the screen over locked apps.
public struct Palette: Equatable, Sendable {
    public let isDark: Bool
    /// The page, and boxes on it.
    public let ink, fill, line: UInt32
    public let text, dim: UInt32
    /// Buttons and picked options, and the text on them.
    public let accent, onAccent: UInt32
    /// Progress and icons.
    public let mint: UInt32
    /// Only what's live or needs a look.
    public let signal: UInt32
    public let danger: UInt32

    /// Deep pine.
    static let dark = Palette(isDark: true, ink: 0x04110E, fill: 0x09201A, line: 0x1C4538, text: 0xF2F4F1, dim: 0x9EBDB0,
                              accent: 0x057554, onAccent: 0xF2F4F1, mint: 0x5CD9A6, signal: 0xFFBD47, danger: 0xFF6B60)
    /// Clean paper with the same greens.
    static let light = Palette(isDark: false, ink: 0xF8FAF8, fill: 0xEAF1ED, line: 0xC6D5CD, text: 0x0E1F19, dim: 0x4C6157,
                               accent: 0x057554, onAccent: 0xFFFFFF, mint: 0x087A57, signal: 0x8F5200, danger: 0xB9251B)
    /// Low sun: warm paper and terracotta, with green for what's live.
    static let afternoon = Palette(isDark: false, ink: 0xFBEFDC, fill: 0xF5E2C5, line: 0xDDC19A, text: 0x2E1D10, dim: 0x6B4F37,
                                   accent: 0xA8481A, onAccent: 0xFFFFFF, mint: 0x9C4316, signal: 0x0B6146, danger: 0xA81E16)
}

/// Who's using this phone. Friends see the Game Center name instead.
public struct Profile: Codable, Equatable, Sendable {
    public static let icons = ["person.fill", "bolt.fill", "flame.fill", "leaf.fill", "mountain.2.fill", "moon.stars.fill",
                               "sun.max.fill", "book.fill", "figure.run", "pawprint.fill", "paintbrush.fill", "gamecontroller.fill"]
    public static let maxName = 30

    public var name: String { didSet { name = String(name.prefix(Self.maxName)) } }
    public var icon: String

    public init(name: String = "", icon: String = icons[0]) {
        self.name = String(name.prefix(Self.maxName))
        self.icon = icon
    }
    /// What to call them on screen.
    public var shownName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "You" : trimmed
    }
}
