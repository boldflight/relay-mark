import SwiftUI
import RelayMarkEditorCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// How a person likes to read. These are the reader's own settings, never part
/// of a document: an app stores this value however it stores preferences. A
/// value written by another version reads as the standard one.
public struct RelayMarkReadingSettings: Codable, Hashable, Sendable {
    /// Relative to the body size the person chose for the whole system.
    public enum TextSize: String, Codable, CaseIterable, Sendable { case compact, standard, large, extraLarge }
    public enum Typeface: String, Codable, CaseIterable, Sendable { case serif, sansSerif, rounded }
    public enum LineSpacing: String, Codable, CaseIterable, Sendable { case compact, standard, relaxed }
    /// `system` uses the platform's own colours; `night` is dark in either appearance.
    public enum Palette: String, Codable, CaseIterable, Sendable { case system, paper, sepia, night }

    public var textSize: TextSize
    public var typeface: Typeface
    public var lineSpacing: LineSpacing
    public var palette: Palette

    public init(textSize: TextSize = .standard, typeface: Typeface = .serif,
                lineSpacing: LineSpacing = .standard, palette: Palette = .system) {
        self.textSize = textSize; self.typeface = typeface; self.lineSpacing = lineSpacing; self.palette = palette
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func value<Value: Decodable>(_ key: CodingKeys) -> Value? { try? fields.decode(Value.self, forKey: key) }
        self.init(textSize: value(.textSize) ?? .standard, typeface: value(.typeface) ?? .serif,
                  lineSpacing: value(.lineSpacing) ?? .standard, palette: value(.palette) ?? .system)
    }
}

public extension RelayMarkReadingSettings.Palette {
    /// The page behind the text, for the host's own bars and margins. Nil for `system`.
    var background: Color? { shades.light.background.map { _ in Color(platform(.background)) } }
    var text: Color { Color(platform(.text)) }
    var secondaryText: Color { Color(platform(.secondary)) }
    /// The appearance this palette needs around it, for `preferredColorScheme`. Nil follows the system.
    var colorScheme: ColorScheme? { self == .night ? .dark : nil }
}

extension RelayMarkReadingSettings.Palette {
    /// The colours of spec/relaymark/reading/palettes-v1.json. `system` leaves
    /// out what the platform supplies.
    struct Shades: Equatable {
        var background, text, secondary, link: UInt32?
        var redLetter: UInt32
    }

    var shades: (light: Shades, dark: Shades) {
        let night = Shades(background: 0x0E1013, text: 0xEDF0F5, secondary: 0xB0B8C4, link: 0x8AB4F8, redLetter: 0xFF8A80)
        return switch self {
        case .system: (Shades(redLetter: 0xB91C1C), Shades(redLetter: 0xFF8A80))
        case .paper: (Shades(background: 0xFCFCFB, text: 0x1C1917, secondary: 0x57534E, link: 0x1D4ED8, redLetter: 0xB91C1C),
                      Shades(background: 0x19191B, text: 0xE9E9EB, secondary: 0xA9A9AB, link: 0x8AB4F8, redLetter: 0xFF8A80))
        case .sepia: (Shades(background: 0xF4E6C4, text: 0x382616, secondary: 0x6E4F2B, link: 0x1F4E8C, redLetter: 0xA11B1B),
                      Shades(background: 0x291F13, text: 0xF2E0B8, secondary: 0xC2A87D, link: 0x9CC3F5, redLetter: 0xFF9A8A))
        case .night: (night, night)
        }
    }

    enum Role { case background, text, secondary, link, redLetter }

    func platform(_ role: Role) -> PlatformColor {
        let key: KeyPath<Shades, UInt32?> = switch role {
        case .background: \.background
        case .text: \.text
        case .secondary: \.secondary
        case .link: \.link
        case .redLetter: \.printedRed
        }
        let (light, dark) = shades
        guard let light = light[keyPath: key], let dark = dark[keyPath: key] else {
            return switch role {
            case .background: .clear
            case .secondary: .secondaryLabelColorCompat
            case .link: PlatformColor(Color.accentColor)
            case .text, .redLetter: .labelColorCompat
            }
        }
        #if os(macOS)
        return NSColor(name: nil) { appearance in
            .reading(appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        }
        #else
        return UIColor { .reading($0.userInterfaceStyle == .dark ? dark : light) }
        #endif
    }
}

private extension RelayMarkReadingSettings.Palette.Shades {
    var printedRed: UInt32? { redLetter }
}

private extension PlatformColor {
    static func reading(_ hex: UInt32) -> PlatformColor {
        PlatformColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                      blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// One reader's settings as fonts, spacing and colours for the shared prose rendering.
struct RelayMarkReadingStyle: Equatable {
    var settings: RelayMarkReadingSettings
    /// The system text size the reader's own size is relative to.
    var systemSize: DynamicTypeSize = .large

    /// Reading text starts from the platform's 17-point body, not the editor's 15.
    var scale: CGFloat {
        let size: CGFloat = switch settings.textSize { case .compact: 0.9; case .standard: 1; case .large: 1.15; case .extraLarge: 1.3 }
        return 17 / 15 * size
    }
    /// Space between lines, in ems.
    var leading: CGFloat {
        switch settings.lineSpacing { case .compact: 0.22; case .standard: 0.42; case .relaxed: 0.68 }
    }
    var textColor: PlatformColor { settings.palette.platform(.text) }
    var secondaryColor: PlatformColor { settings.palette.platform(.secondary) }
    var redLetterColor: PlatformColor { settings.palette.platform(.redLetter) }

    /// The reader's typeface at the same size and weight.
    func typeface(_ font: PlatformFont) -> PlatformFont {
        #if os(macOS)
        let design: NSFontDescriptor.SystemDesign = switch settings.typeface { case .serif: .serif; case .sansSerif: .default; case .rounded: .rounded }
        return font.fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: font.pointSize) } ?? font
        #else
        let design: UIFontDescriptor.SystemDesign = switch settings.typeface { case .serif: .serif; case .sansSerif: .default; case .rounded: .rounded }
        return font.fontDescriptor.withDesign(design).map { UIFont(descriptor: $0, size: font.pointSize) } ?? font
        #endif
    }
}
