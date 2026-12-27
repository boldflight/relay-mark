import RelayMarkEditorCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A checklist item's paragraph: TextKit's own layout and drawing, and the
/// checklist and task glyph beside the title.
///
/// The item has an ordinary `NSTextList` whose marker is a thin space, so offsets, selection
/// and layout are those of any list, and every title starts in the column of the other
/// lists at any text size: checkbox characters have two widths and outgrow the indent of
/// large text. The glyph stands in that indent, whatever marker TextKit lays out. Text
/// that leaves the paper has a box or check: see `RelayListClipboard`.
final class RelayChecklistFragment: NSTextLayoutFragment {
    /// Asked when drawing, so a Task's status can change without the text changing.
    private let glyph: @MainActor () -> RelayMarkTaskGlyph
    private let color: @MainActor (RelayMarkTaskGlyph.Tint) -> PlatformColor

    init(element: NSTextListElement, color: @escaping @MainActor (RelayMarkTaskGlyph.Tint) -> PlatformColor,
         glyph: @escaping @MainActor () -> RelayMarkTaskGlyph) {
        self.glyph = glyph
        self.color = color
        super.init(textElement: element, range: element.elementRange)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The space between the glyph and the title, for each point of the text's size.
    private static let gapPerPoint: CGFloat = 0.25

    /// The square the glyph fills and where the title starts. The glyph has the design's
    /// proportion to the text, within the line's height, and stops growing where it and the
    /// gap fill the indent TextKit gives each level. It is centred in that indent, or as
    /// near as leaves the gap.
    private var slot: (glyph: CGRect, title: CGFloat)? {
        guard let element = textElement as? NSTextListElement, let line = textLineFragments.first else { return nil }
        let shown = line.attributedString
        // The element's contents leave out the line's end, and are nil without a title.
        let start = shown.length - (element.contents?.length ?? 0) - (shown.string.hasSuffix("\n") ? 1 : 0)
        guard start >= 0, start < NSMaxRange(line.characterRange), shown.length > 0,
              let font = shown.attribute(.font, at: max(0, start - 1), effectiveRange: nil) as? PlatformFont,
              let style = shown.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle, !style.textLists.isEmpty else { return nil }
        let bounds = line.typographicBounds
        let title = bounds.minX + line.locationForCharacter(at: start).x, before = bounds.minX + line.locationForCharacter(at: 0).x
        let indent = style.headIndent / CGFloat(style.textLists.count)
        guard indent > 0 else { return nil }
        let size = min(font.pointSize, indent / (RelayMarkTaskGlyph.sizePerPoint + Self.gapPerPoint))
        let diameter = min(size * RelayMarkTaskGlyph.sizePerPoint, bounds.height)
        let away = max(indent / 2, size * Self.gapPerPoint + diameter / 2)
        let centre = before > title ? title + away : title - away
        return (CGRect(x: centre - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter), title)
    }

    /// Where a tap ticks the item, in container coordinates: a comfortable width
    /// around the glyph that stops halfway to the title, on the item's first line.
    var checkbox: CGRect? {
        guard let slot, let line = textLineFragments.first else { return nil }
        let reach = max(22, slot.glyph.width / 2), leading = slot.title > slot.glyph.midX
        let edge = (slot.title + (leading ? slot.glyph.maxX : slot.glyph.minX)) / 2
        let left = leading ? slot.glyph.midX - reach : max(edge, slot.glyph.midX - reach)
        let right = leading ? min(edge, slot.glyph.midX + reach) : slot.glyph.midX + reach
        let bottom = textLineFragments.count == 1 ? layoutFragmentFrame.height : line.typographicBounds.maxY
        return CGRect(x: left, y: 0, width: right - left, height: bottom)
            .offsetBy(dx: layoutFragmentFrame.minX, dy: layoutFragmentFrame.minY)
    }

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        return slot.map { bounds.union($0.glyph) } ?? bounds
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        guard let slot else { return super.draw(at: point, in: context) }
        let glyph = glyph, color = color
        // The text views draw on the main thread, in the appearance the colour is resolved for.
        let shown = MainActor.assumeIsolated { let glyph = glyph(); return (glyph: glyph, tint: color(glyph.tint).cgColor) }
        super.draw(at: point, in: context)
        shown.glyph.draw(in: context, rect: slot.glyph.offsetBy(dx: point.x, dy: point.y), tint: shown.tint)
    }
}

extension NSTextList.MarkerFormat {
    /// The two states of a checklist item, as spaces of one width.
    static let tickedItem = Self(rawValue: "\u{202F}")
    static let untickedItem = Self(rawValue: "\u{2009}")
}

extension NSTextListElement {
    /// Whether this is a checklist item's first paragraph, and ticked.
    var checklistState: Bool? {
        switch textList.markerFormat {
        case .tickedItem: true
        case .untickedItem: false
        default: nil
        }
    }
}

/// The paper's linked items on screen, whose status can change without the text changing.
@MainActor
final class RelayLinkedTaskFragments {
    private let shown = NSHashTable<RelayChecklistFragment>.weakObjects()

    func add(_ fragment: RelayChecklistFragment) { shown.add(fragment) }

    /// Where each is drawn, in container coordinates.
    var frames: [CGRect] {
        shown.allObjects.map { $0.renderingSurfaceBounds.offsetBy(dx: $0.layoutFragmentFrame.minX, dy: $0.layoutFragmentFrame.minY) }
    }
}

/// Takes a tap or click on a checklist glyph and leaves every other to the text view.
@MainActor
final class RelayChecklistTap: NSObject {
    static let name = "relaymark.checklist-glyph"
    private weak var view: CollaborationTextView?

    #if os(macOS)
    typealias Recognizer = NSClickGestureRecognizer
    #else
    typealias Recognizer = UITapGestureRecognizer
    #endif

    init(_ view: CollaborationTextView) {
        self.view = view
        super.init()
        let tap = Recognizer(target: self, action: #selector(tapped(_:)))
        #if !os(macOS)
        tap.name = Self.name
        #endif
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    @objc private func tapped(_ tap: Recognizer) {
        guard tap.state == .ended, let view else { return }
        _ = toggle(at: tap.location(in: view))
    }

    func toggle(at point: CGPoint) -> Bool {
        guard let view, let item = view.checklistItem(at: point) else { return false }
        return view.onTaskCheckbox?(item) ?? false
    }
}

#if os(macOS)
extension RelayChecklistTap: NSGestureRecognizerDelegate {
    /// A click with a modifier extends the selection or opens a menu.
    func gestureRecognizer(_ recognizer: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool {
        guard let view, event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command]) else { return false }
        return view.checklistItem(at: view.convert(event.locationInWindow, from: nil)) != nil
    }
}
#else
extension RelayChecklistTap: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        view.map { $0.checklistItem(at: touch.location(in: $0)) != nil } ?? false
    }
    /// The text view's own taps would also move the caret and bring up the keyboard.
    /// They wait only for a touch on a glyph; scrolling and selecting never do.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UITapGestureRecognizer
    }
}
#endif
