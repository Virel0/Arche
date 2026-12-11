import SwiftUI

// Design tokens. Same values as design/prototype/tokens.css, so the prototype
// and the app can be compared side by side.

nonisolated extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum Tokens {
    // App chrome (dark only: the library is a room with the lights down).
    static let bg = Color(hex: 0x0B0B10)
    static let surface = Color(hex: 0x17171E)
    static let surface2 = Color(hex: 0x22222B)
    static let line = Color(hex: 0x2E2E39)
    static let text = Color(hex: 0xECEBE7)       // contrast on bg 16.4:1
    static let muted = Color(hex: 0xA4A2AD)      // contrast on bg 7.6:1
    static let accentFallback = Color(hex: 0xD9B26F)
    static let onAccent = Color(hex: 0x17130B)
    static let danger = Color(hex: 0xFF8A7A)
    static let scrim = Color.black.opacity(0.72)

    enum Space {
        static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16
        static let s5: CGFloat = 24, s6: CGFloat = 32, s7: CGFloat = 48, s8: CGFloat = 64
    }

    enum Radius {
        static let cover: CGFloat = 6
        static let card: CGFloat = 14
    }

    /// The story easing: slow in, slower out. Used for camera moves and chapter cards.
    static let story = Animation.timingCurve(0.45, 0, 0.2, 1, duration: 0.7)
    static let ui = Animation.easeOut(duration: 0.18)
}

/// Page themes for books. Every text/background pair is at least 7:1 except Night,
/// which is deliberately softer than white (10.6:1) to cut glare in a dark room.
enum PageTheme: String, CaseIterable, Identifiable, Codable {
    case paper, day, dusk, night
    var id: String { rawValue }

    var name: String {
        switch self {
        case .paper: "Paper"
        case .day: "Day"
        case .dusk: "Dusk"
        case .night: "Night"
        }
    }

    var background: Color {
        switch self {
        case .paper: Color(hex: 0xF3ECDF)
        case .day: Color(hex: 0xFBFBF9)
        case .dusk: Color(hex: 0x2A2826)
        case .night: .black
        }
    }

    var text: Color {
        switch self {
        case .paper: Color(hex: 0x2B2620)
        case .day: Color(hex: 0x1C1C1E)
        case .dusk: Color(hex: 0xDCD6CA)
        case .night: Color(hex: 0xBDB8AE)
        }
    }

    var muted: Color {
        switch self {
        case .paper: Color(hex: 0x6B6153)
        case .day: Color(hex: 0x5F5F66)
        case .dusk: Color(hex: 0xA39D92)
        case .night: Color(hex: 0x85817A)
        }
    }

    var uiText: UIColor { UIColor(text) }
    var uiBackground: UIColor { UIColor(background) }
    var isDark: Bool { self == .dusk || self == .night }

    /// Accent on this page: the brand gold on dark pages; a deeper bronze on light ones,
    /// where the gold would fall to about 2:1. Bronze on Paper is 5.0:1.
    var accent: Color { isDark ? Tokens.accentFallback : Color(hex: 0x7F5F24) }
    /// Text on an accent-filled button: dark ink on gold (9:1), white on bronze (5.9:1).
    var onAccent: Color { isDark ? Tokens.onAccent : .white }
    var colorScheme: ColorScheme { isDark ? .dark : .light }
}
