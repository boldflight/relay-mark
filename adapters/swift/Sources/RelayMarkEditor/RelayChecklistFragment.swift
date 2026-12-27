import RelayMarkEditorCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A checklist item's paragraph: TextKit's own layout and drawing, with the
/// checklist and task glyph in place of the checkbox marker.
///
/// The text keeps its ordinary `NSTextList` marker, so offsets, selection, copying
/// and layout are those of any list. Only the marker's own characters, where
/// TextKit placed them, are left out of the drawing and the glyph drawn there
/// instead. If a system ever lays the marker out another way, its checkbox shows.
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

    /// The least space between the glyph and the title.
    private static let gap: CGFloat = 4

    /// The marker TextKit laid out, the square the glyph fills and where the title
    /// starts. The glyph has the design's proportion to the text, within the line's
    /// height. It is centred where an unticked marker is, or as near as leaves the title clear.
    private var slot: (marker: CGRect, glyph: CGRect, title: CGFloat)? {
        guard let element = textElement as? NSTextListElement, let line = textLineFragments.first else { return nil }
        let shown = line.attributedString.string as NSString
        // The element's contents leave out the line's end, and are nil without a title.
        let start = shown.length - (element.contents?.length ?? 0) - (shown.hasSuffix("\n") ? 1 : 0)
        let marker = shown.range(of: element.textList.marker(forItemNumber: 1), range: NSRange(location: 0, length: max(0, start)))
        guard marker.length > 0, start < NSMaxRange(line.characterRange),
              let font = line.attributedString.attribute(.font, at: marker.location, effectiveRange: nil) as? PlatformFont else { return nil }
        let bounds = line.typographicBounds
        func x(_ index: Int) -> CGFloat { bounds.minX + line.locationForCharacter(at: index).x }
        let edges = [x(marker.location), x(NSMaxRange(marker))].sorted(), width = edges[1] - edges[0], title = x(start)
        guard width > 0 else { return nil }
        let diameter = min(font.pointSize * RelayMarkTaskGlyph.sizePerPoint, bounds.height)
        let half = RelayListElement.checkbox(font) / 2, clear = diameter / 2 + Self.gap
        let middle = title > edges[0] ? edges[0] + half : edges[1] - half
        let centre = title > middle ? min(middle, title - clear) : max(middle, title + clear)
        return (CGRect(x: edges[0], y: bounds.minY, width: width, height: bounds.height),
                CGRect(x: centre - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter), title)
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
        context.saveGState()
        context.addRect(renderingSurfaceBounds.offsetBy(dx: point.x, dy: point.y).insetBy(dx: -1, dy: -1))
        context.addRect(slot.marker.offsetBy(dx: point.x, dy: point.y))
        context.clip(using: .evenOdd)
        super.draw(at: point, in: context)
        context.restoreGState()
        shown.glyph.draw(in: context, rect: slot.glyph.offsetBy(dx: point.x, dy: point.y), tint: shown.tint)
    }
}

extension NSTextList.MarkerFormat {
    static let tickedItem = Self(rawValue: "☑")
    static let untickedItem = Self(rawValue: "☐")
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
