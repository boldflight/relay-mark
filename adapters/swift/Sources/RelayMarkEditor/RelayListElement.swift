import RelayMarkEditorCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A list paragraph whose title clears its marker at every text size.
///
/// TextKit sets a list's marker 11 points in and its title at 36, whatever the text
/// size, so larger markers touch their titles or push them on to the next tab stop.
/// This moves the title's stop, and the indent of its wrapped lines with it, once the
/// marker needs the room. A column that already leaves it is TextKit's own, unchanged.
///
/// The element stays the one TextKit made. It alone knows which characters are its
/// marker's, so an element made in its place would misplace the caret. `fit` changes
/// only its class, and this class overrides only `attributedString`, the string TextKit
/// documents as the one it displays. If a system lays a list out some other way, the
/// list looks as TextKit draws it. A subclass set this way can store nothing itself.
final class RelayListElement: NSTextListElement {
    /// The least space between a marker and its title, for each point of text size.
    /// A number's is a word space, which most have more of: they keep two digits' room.
    private static let gap: CGFloat = 0.4, numberGap: CGFloat = 0.25

    static func fit(_ element: NSTextElement) {
        guard type(of: element) == NSTextListElement.self else { return }
        object_setClass(element, RelayListElement.self)
    }

    /// TextKit reads the string many times in one layout.
    private final class Fitted {
        let source, string: NSAttributedString
        init(_ source: NSAttributedString, _ string: NSAttributedString) { self.source = source; self.string = string }
    }
    nonisolated(unsafe) private static var fitted: UInt8 = 0

    override var attributedString: NSAttributedString {
        let source = super.attributedString
        if let kept = objc_getAssociatedObject(self, &Self.fitted) as? Fitted, kept.source === source { return kept.string }
        let string = Self.fit(source, list: textList)
        objc_setAssociatedObject(self, &Self.fitted, Fitted(source, string), .OBJC_ASSOCIATION_RETAIN)
        return string
    }

    private static func fit(_ source: NSAttributedString, list: NSTextList) -> NSAttributedString {
        let parts = source.string.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty, !parts[1].isEmpty,
              let font = source.attribute(.font, at: 1, effectiveRange: nil) as? PlatformFont,
              let style = source.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
              let stops = style.tabStops as [NSTextTab]?, stops.count >= 2, style.headIndent == stops[1].location else { return source }
        let room = room(for: String(parts[1]), list: list, font: font)
        let title = (stops[0].location + room).rounded(.down)
        guard title > stops[1].location, let moved = style.mutableCopy() as? NSMutableParagraphStyle else { return source }
        moved.tabStops = [stops[0], NSTextTab(textAlignment: stops[1].alignment, location: title)] + stops.dropFirst(2).filter { $0.location > title }
        moved.headIndent = title
        let result = NSMutableAttributedString(attributedString: source)
        result.addAttribute(.paragraphStyle, value: moved, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// From the marker's leading edge to the title. It depends on the kind of list and
    /// the text size and not on the item, so a list's titles share one column.
    private static func room(for marker: String, list: NSTextList, font: PlatformFont) -> CGFloat {
        let size = font.pointSize
        if [.tickedItem, .untickedItem].contains(list.markerFormat) {
            return checkbox(font) / 2 + size * RelayMarkTaskGlyph.sizePerPoint / 2 + size * gap
        }
        guard list.isOrdered else { return width(marker, font) + size * gap }
        // Every number has the room two digits take. More digits, or a much wider face
        // such as code, take what they need.
        let digits = String(marker.map { $0.isNumber ? "0" : $0 })
        let usual = width("00.", .systemFont(ofSize: size)) + size * numberGap, own = width(digits, font)
        return own + size * 0.1 > usual ? own + size * numberGap : usual
    }

    /// The width of an unticked checkbox. The glyph is centred on it, ticked or not:
    /// the ticked character is wider, and the glyphs too would leave their column.
    static func checkbox(_ font: PlatformFont) -> CGFloat {
        width(NSTextList(markerFormat: .untickedItem, options: 0).marker(forItemNumber: 1), .systemFont(ofSize: font.pointSize))
    }

    /// Kept, since a keystroke lays out every list line on screen and few widths occur.
    /// Layout runs on the main thread: the delegate that calls `fit` asserts it.
    nonisolated(unsafe) private static var widths: [PlatformFont: [String: CGFloat]] = [:]

    private static func width(_ text: String, _ font: PlatformFont) -> CGFloat {
        if let known = widths[font]?[text] { return known }
        let width = (text as NSString).size(withAttributes: [.font: font]).width
        widths[font, default: [:]][text] = width
        return width
    }
}
