import SwiftUI
import UIKit

// Hovir's small design system, shared by the app, the keyboard and the widgets. Views use these tokens
// instead of literal colours, sizes and fonts, so a restyle is a change here only.

extension Color {
    /// Brand: Ukrainian blue. Light/dark pairs keep contrast with white symbols (light) and on black (dark).
    static let brand = dynamic(light: 0x0057B7, dark: 0x4D9FFF)
    /// Pale brand fill: selected chips, the keyboard's language pill track.
    static let brandSoft = dynamic(light: 0xD6E8FF, dark: 0x0B2F5E)
    /// "Recording": warm red, used for every listening state (orb, waveform, Live Activity).
    static let live = dynamic(light: 0xF04438, dark: 0xF97066)
    /// Ukrainian yellow: the second colour of the brand glow and the app icon's background. Never under white text.
    static let accent = dynamic(light: 0xFFD500, dark: 0xFFD500)

    /// One colour per spoken language (phrase chips in translation): Ukrainian blue, English orange, others violet.
    static func language(_ code: String) -> Color {
        switch code {
        case "uk": brand
        case "en": dynamic(light: 0xB45309, dark: 0xFFB547)
        case "": .secondary
        default: dynamic(light: 0x7C3AED, dark: 0xA78BFA)
        }
    }

    /// Raised surface for text-bearing cards (never glass under text).
    static let surface = Color(uiColor: .secondarySystemBackground)

    static func dynamic(light: Int, dark: Int) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? uiColor(dark) : uiColor(light) })
    }

    private static func uiColor(_ hex: Int) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

/// Spacing scale (pt). Layouts pick from these instead of ad-hoc numbers.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

/// Corner radii (pt).
enum Radius {
    static let chip: CGFloat = 10
    static let card: CGFloat = 20
    /// Settings' and History's cards and page heads: rounder, as iOS 26's own glass cards (lite and real alike)
    static let surface: CGFloat = 28
}

/// Type styles: rounded for the user's words and big titles, the system face for everything else.
extension Font {
    static let transcript = Font.system(.title, design: .rounded, weight: .medium)
    static let transcriptSmall = Font.system(.title3, design: .rounded, weight: .medium)
    /// large headings ("Say something."): SF Pro, not rounded: the rounded face is the wordmark's
    static let display = Font.system(.largeTitle, design: .default, weight: .bold)
    static let label = Font.subheadline.weight(.semibold)
    static let hint = Font.footnote.weight(.medium)
}

/// Mic button sizes: the app's main screen and the keyboard.
enum OrbSize {
    static let app: CGFloat = 88
    static let keyboard: CGFloat = 84
}
