import SwiftUI
import UIKit
import WidgetKit

/// The looks the user can choose in Settings.
nonisolated enum ThemeKind: String, CaseIterable, Identifiable, Sendable {
    case popsicle, sunset, midnight, outlines
    var id: String { rawValue }

    var name: String {
        switch self {
        case .popsicle: String(localized: "Popsicle")
        case .sunset: String(localized: "Sunset")
        case .midnight: String(localized: "Midnight")
        case .outlines: String(localized: "Bold outlines")
        }
    }

    /// Where the choice is kept: the shared app group, so the widget follows it.
    static var stored: ThemeKind {
        get { UserDefaults(suiteName: SharedStore.groupID)?.string(forKey: "theme").flatMap(ThemeKind.init) ?? .popsicle }
        set {
            UserDefaults(suiteName: SharedStore.groupID)?.set(newValue.rawValue, forKey: "theme")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

/// Everything a look decides: page colours, year colours and shapes.
nonisolated struct Theme: Sendable {
    let kind: ThemeKind
    /// One or two colours per year; two make a gradient.
    let years: [[Color]]
    /// Text and icons on top of a year colour.
    let onYear: Color
    let paper: Color
    let ink: Color
    let card: Color
    let muted: Color
    /// The main button ("Watch everything").
    let accent: [Color]
    let onAccent: Color
    /// Thick black outlines and hard shadows instead of soft ones.
    let outlined: Bool
    /// The look is always dark, whatever the system setting.
    let alwaysDark: Bool

    static func of(_ kind: ThemeKind) -> Theme {
        switch kind {
        case .popsicle:
            Theme(kind: kind,
                  years: [[0xFF4F6D], [0xF2600C], [0x00A37A], [0x2E7CF6], [0x8A4DFF], [0xE0369B], [0x0F9BB5]].map { $0.map(Color.init(hex:)) },
                  onYear: .white,
                  paper: Color(light: 0xFFFFFF, dark: 0x111114),
                  ink: Color(light: 0x1B1B2F, dark: 0xF4F4F8),
                  card: Color(light: 0xF2F2F7, dark: 0x232326),
                  muted: Color(light: 0x86868F, dark: 0x9C9CA6),
                  accent: [Color(hex: 0xFF4F6D)], onAccent: .white,
                  outlined: false, alwaysDark: false)
        case .sunset:
            Theme(kind: kind,
                  years: [[0xFF5A5F, 0xF2660C], [0xE0369B, 0x8A4DFF], [0x0F9BB5, 0x16A34A], [0x2E7CF6, 0x7C4DFF],
                          [0xF2660C, 0xE8A10A], [0x8A4DFF, 0xE0369B], [0x16A34A, 0x0F9BB5]].map { $0.map(Color.init(hex:)) },
                  onYear: .white,
                  paper: Color(light: 0xFFFFFF, dark: 0x111114),
                  ink: Color(light: 0x1C1A2E, dark: 0xF4F4F8),
                  card: Color(light: 0xF3F2F8, dark: 0x232326),
                  muted: Color(light: 0x86868F, dark: 0x9C9CA6),
                  accent: [Color(hex: 0xFF5A5F), Color(hex: 0xE0369B)], onAccent: .white,
                  outlined: false, alwaysDark: false)
        case .midnight:
            Theme(kind: kind,
                  years: [[0xFF4F6D], [0xF2600C], [0x00A37A], [0x2E7CF6], [0x8A4DFF], [0xE0369B], [0x0F9BB5]].map { $0.map(Color.init(hex:)) },
                  onYear: .white,
                  paper: Color(hex: 0x14162B),
                  ink: .white,
                  card: Color(hex: 0x23264A),
                  muted: Color(hex: 0x9EA3C8),
                  accent: [Color(hex: 0xFF4F6D)], onAccent: .white,
                  outlined: false, alwaysDark: true)
        case .outlines:
            Theme(kind: kind,
                  years: [[0xFF6B6B], [0xFFD23F], [0x7AE0C3], [0x74B9FF], [0xC49BFF], [0xFF9F43], [0x5CE1E6]].map { $0.map(Color.init(hex:)) },
                  onYear: Color(hex: 0x111111),
                  paper: Color(light: 0xFFFFFF, dark: 0x161616),
                  ink: Color(light: 0x111111, dark: 0xFFFFFF),
                  card: Color(light: 0xFFFFFF, dark: 0x262626),
                  muted: Color(light: 0x5E5E66, dark: 0xA8A8B0),
                  accent: [Color(hex: 0x111111)], onAccent: .white,
                  outlined: true, alwaysDark: false)
        }
    }
}

/// The colours of the chosen look. Views read these; the app rebuilds its
/// screens when the look changes.
nonisolated enum Palette {
    nonisolated(unsafe) static var theme = Theme.of(ThemeKind.stored)

    static var years: [Color] { theme.years.map { $0[0] } }

    /// The main colour of a year (for text, icons and glows).
    static func color(yearsAgo: Int) -> Color {
        colors(yearsAgo: yearsAgo)[0]
    }

    static func colors(yearsAgo: Int) -> [Color] {
        theme.years[(max(yearsAgo, 1) - 1) % theme.years.count]
    }

    /// A year's colour as a fill: solid, or a diagonal gradient.
    static func fill(yearsAgo: Int) -> AnyShapeStyle {
        fill(colors(yearsAgo: yearsAgo))
    }

    static func fill(_ colors: [Color]) -> AnyShapeStyle {
        colors.count == 1
            ? AnyShapeStyle(colors[0])
            : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    static var accent: AnyShapeStyle { fill(theme.accent) }
    static var onYear: Color { theme.onYear }
    static var onAccent: Color { theme.onAccent }
    static var ink: Color { theme.ink }
    static var paper: Color { theme.paper }
    static var card: Color { theme.card }
    static var muted: Color { theme.muted }
    static var outlined: Bool { theme.outlined }
    /// The outline and hard-shadow colour for Bold outlines: black, or light
    /// in dark mode so it still shows.
    static let outline = Color(light: 0x111111, dark: 0xEDEDED)
    /// Fixed brand colour, for the app's tint and the widget's empty state.
    static let coral = Color(hex: 0xFF4F6D)
    static let mint = Color(hex: 0x00A37A)
    static let sky = Color(hex: 0x2E7CF6)
    static let sun = Color(hex: 0xF2600C)
}

/// A filled box in the current look: soft shadow, or black outline with a
/// hard offset shadow for Bold outlines.
struct ThemedBox<S: Shape>: ViewModifier {
    let fill: AnyShapeStyle
    let shape: S
    var raised = true

    func body(content: Content) -> some View {
        content
            .background(fill, in: shape)
            .overlay { if Palette.outlined { shape.stroke(Palette.outline, lineWidth: 2) } }
            .background {
                if raised {
                    if Palette.outlined {
                        shape.fill(Palette.outline).offset(x: 3, y: 3)
                    } else {
                        shape.fill(.black.opacity(0.16)).offset(y: 4)
                    }
                }
            }
    }
}

extension View {
    /// A box in the current look; corners square for Bold outlines.
    func themedBox(_ fill: AnyShapeStyle, cornerRadius: CGFloat, raised: Bool = true) -> some View {
        modifier(ThemedBox(fill: fill,
                           shape: RoundedRectangle(cornerRadius: Palette.outlined ? 0 : cornerRadius, style: .continuous),
                           raised: raised))
    }

    func themedCircle(_ fill: AnyShapeStyle, raised: Bool = true) -> some View {
        modifier(ThemedBox(fill: fill, shape: Circle(), raised: raised))
    }
}

nonisolated extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

nonisolated extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// "1 year ago", "7 years ago".
nonisolated func yearsAgoText(_ yearsAgo: Int) -> String {
    yearsAgo == 1 ? String(localized: "1 year ago") : String(localized: "\(yearsAgo) years ago")
}
