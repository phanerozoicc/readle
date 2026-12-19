import AppKit
import SwiftUI

/// The one look shared by every Readle screen.
///
/// Glass belongs to navigation and controls (`View.readleGlass(in:)`). Reading content stays on `paper`.
public enum ReadleTheme {
    public static let accent = adaptive(\.accent)
    public static let accentSoft = adaptive(\.accentSoft)
    public static let ink = adaptive(\.ink)
    public static let secondary = adaptive(\.secondary)
    public static let muted = adaptive(\.muted)
    public static let separator = adaptive(\.separator)
    /// Opaque reading background.
    public static let paper = adaptive(\.paper)
    /// Opaque cards, selected segments, and the Reduce Transparency stand-in for glass.
    public static let surface = adaptive(\.surface)
    /// Opaque explanation panels, dialogs, and toasts.
    public static let panel = adaptive(\.panel)
    /// Background of a word still being learned.
    public static let highlight = adaptive(\.highlight)
    /// Background of the selected or hovered word.
    public static let selection = adaptive(\.selection)
    public static let success = adaptive(\.success)
    /// Background of the sentence open in the explanation panel.
    public static let activeSentence = adaptive(\.activeSentence)
    /// Background of the sentence being read aloud.
    public static let playingSentence = adaptive(\.playingSentence)

    public static func readingFont(size: CGFloat) -> Font {
        .system(size: size, design: .serif)
    }

    private static func adaptive(_ keyPath: KeyPath<Palette, NSColor>) -> Color {
        let light = Palette.light[keyPath: keyPath]
        let dark = Palette.dark[keyPath: keyPath]
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }
}

/// Reading text size. `nil` from `smaller` or `larger` marks the end of the range.
public struct ReadingSize: RawRepresentable, Hashable, Sendable {
    public let rawValue: Int

    public static let range = 17...27
    public static let standard = ReadingSize(rawValue: 21)!

    public init?(rawValue: Int) {
        guard Self.range.contains(rawValue) else { return nil }
        self.rawValue = rawValue
    }

    public init(clamping value: Int) {
        rawValue = min(max(value, Self.range.lowerBound), Self.range.upperBound)
    }

    public var smaller: ReadingSize? { ReadingSize(rawValue: rawValue - 1) }
    public var larger: ReadingSize? { ReadingSize(rawValue: rawValue + 1) }

    public var font: Font {
        ReadleTheme.readingFont(size: CGFloat(rawValue))
    }

    /// Extra space between lines so reading text sits at about 1.85 times the font size.
    public var lineSpacing: CGFloat {
        CGFloat(rawValue) * 0.66
    }

    public var label: String {
        "\(rawValue) pt"
    }
}

extension ReadingSize: CaseIterable {
    public static var allCases: [ReadingSize] {
        range.compactMap(ReadingSize.init(rawValue:))
    }
}

public enum ReadleSpacing {
    public static let xs: CGFloat = 4
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
    public static let xl: CGFloat = 24
}

public enum ReadleRadius {
    /// Grammar chips and inline tags.
    public static let chip: CGFloat = 4
    /// Icon buttons and small fields.
    public static let small: CGFloat = 6
    /// Sidebar rows and toasts.
    public static let row: CGFloat = 11
    /// Reading pages and explanation panels.
    public static let panel: CGFloat = 15
    /// Windows, dialogs, and the desktop widget.
    public static let window: CGFloat = 22
}

private struct Palette {
    let accent: NSColor
    let accentSoft: NSColor
    let ink: NSColor
    let secondary: NSColor
    let muted: NSColor
    let separator: NSColor
    let paper: NSColor
    let surface: NSColor
    let panel: NSColor
    let highlight: NSColor
    let selection: NSColor
    let success: NSColor
    let activeSentence: NSColor
    let playingSentence: NSColor

    static let light = Palette(
        accent: NSColor(hex: 0x00_7A_FF),
        accentSoft: NSColor(hex: 0xE2_ED_FC),
        ink: NSColor(hex: 0x1D_1D_1F),
        secondary: NSColor(hex: 0x60_65_70),
        muted: NSColor(hex: 0x77_77_7E),
        separator: NSColor(hex: 0xDE_DE_E2),
        paper: NSColor(hex: 0xFF_FF_FF),
        surface: NSColor(hex: 0xFF_FF_FF),
        panel: NSColor(hex: 0xF7_F8_FA),
        highlight: NSColor(hex: 0xEE_F4_FC),
        selection: NSColor(hex: 0xCF_E4_FF),
        success: NSColor(hex: 0x2B_87_51),
        activeSentence: NSColor(hex: 0xEA_F2_FE),
        playingSentence: NSColor(hex: 0xEA_F5_EE)
    )

    static let dark = Palette(
        accent: NSColor(hex: 0x40_9C_FF),
        accentSoft: NSColor(hex: 0x1E_3C_60),
        ink: NSColor(hex: 0xF2_F2_F7),
        secondary: NSColor(hex: 0xB2_B2_BA),
        muted: NSColor(hex: 0xA0_A0_A9),
        separator: NSColor(hex: 0x44_44_48),
        paper: NSColor(hex: 0x24_24_26),
        surface: NSColor(hex: 0x3A_3A_3C),
        panel: NSColor(hex: 0x2C_2C_2E),
        highlight: NSColor(hex: 0x29_38_49),
        selection: NSColor(hex: 0x23_4E_7C),
        success: NSColor(hex: 0x7B_C7_98),
        activeSentence: NSColor(hex: 0x23_38_4F),
        playingSentence: NSColor(hex: 0x29_3C_30)
    )
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
