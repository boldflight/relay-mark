import RelayMarkEditorCore
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The paragraph of a checklist item linked to a Task: TextKit's own layout and
/// drawing, with the Task's status in place of the checkbox marker.
///
/// The text keeps its ordinary `NSTextList` marker, so offsets, selection, copying
/// and layout are those of any checklist item. Only the marker's own characters,
/// where TextKit placed them, are left out of the drawing and the status drawn
/// there instead. Without a status, or if a system ever lays the marker out
/// another way, the ordinary checkbox shows.
final class RelayLinkedTaskFragment: NSTextLayoutFragment {
    /// The Task's status as the host has it, asked when drawing.
    private let status: @MainActor () -> RelayMarkTaskGlyph?

    init(element: NSTextListElement, status: @escaping @MainActor () -> RelayMarkTaskGlyph?) {
        self.status = status
        super.init(textElement: element, range: element.elementRange)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The marker TextKit laid out, and the square centred on it that the status
    /// fills: in the design's proportion to the text, or as large as the space
    /// before the title allows, and never smaller than the checkbox.
    private var slot: (marker: CGRect, glyph: CGRect)? {
        guard let element = textElement as? NSTextListElement, let line = textLineFragments.first else { return nil }
        let shown = line.attributedString.string as NSString
        let title = shown.length - (element.contents?.length ?? shown.length)
        let marker = shown.range(of: element.textList.marker(forItemNumber: 1), range: NSRange(location: 0, length: max(0, title)))
        guard marker.length > 0, title < NSMaxRange(line.characterRange),
              let font = line.attributedString.attribute(.font, at: marker.location, effectiveRange: nil) as? PlatformFont else { return nil }
        let bounds = line.typographicBounds
        func x(_ index: Int) -> CGFloat { bounds.minX + line.locationForCharacter(at: index).x }
        let edges = [x(marker.location), x(NSMaxRange(marker))].sorted()
        let width = edges[1] - edges[0], centre = CGPoint(x: (edges[0] + edges[1]) / 2, y: bounds.midY)
        guard width > 0 else { return nil }
        let clear = 2 * (abs(x(title) - centre.x) - 4)
        let diameter = max(width, min(font.pointSize * RelayMarkTaskGlyph.sizePerPoint, clear))
        return (CGRect(x: edges[0], y: bounds.minY, width: width, height: bounds.height),
                CGRect(x: centre.x - diameter / 2, y: centre.y - diameter / 2, width: diameter, height: diameter))
    }

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds
        return slot.map { bounds.union($0.glyph) } ?? bounds
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let status = status
        // The text views draw on the main thread, in the appearance the colour is resolved for.
        let shown = MainActor.assumeIsolated { status().map { (glyph: $0, tint: PlatformColor($0.tint.color).cgColor) } }
        guard let shown, let slot else { return super.draw(at: point, in: context) }
        context.saveGState()
        context.addRect(renderingSurfaceBounds.offsetBy(dx: point.x, dy: point.y).insetBy(dx: -1, dy: -1))
        context.addRect(slot.marker.offsetBy(dx: point.x, dy: point.y))
        context.clip(using: .evenOdd)
        super.draw(at: point, in: context)
        context.restoreGState()
        shown.glyph.draw(in: context, rect: slot.glyph.offsetBy(dx: point.x, dy: point.y), tint: shown.tint)
    }
}

/// The paper's linked items on screen, whose status can change without the text changing.
@MainActor
final class RelayLinkedTaskFragments {
    private let shown = NSHashTable<RelayLinkedTaskFragment>.weakObjects()

    /// TextKit's own fragment for every paragraph but a linked item's.
    func fragment(for element: NSTextElement,
                  status: @escaping @MainActor (_ entityID: String, _ checked: Bool) -> RelayMarkTaskGlyph?) -> NSTextLayoutFragment {
        guard let item = element as? NSTextListElement, let contents = item.contents, contents.length > 0,
              let task = contents.attribute(.relayTaskItem, at: 0, effectiveRange: nil) as? RelayTaskItemRun, let entity = task.entityID
        else { return NSTextLayoutFragment(textElement: element, range: element.elementRange) }
        let fragment = RelayLinkedTaskFragment(element: item) { [checked = task.checked] in status(entity, checked) }
        shown.add(fragment)
        return fragment
    }

    /// Where each is drawn, in container coordinates.
    var frames: [CGRect] {
        shown.allObjects.map { $0.renderingSurfaceBounds.offsetBy(dx: $0.layoutFragmentFrame.minX, dy: $0.layoutFragmentFrame.minY) }
    }
}
