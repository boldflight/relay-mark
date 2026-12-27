import Foundation
@testable import RelayMarkEditor
@testable import RelayMarkEditorCore
import RelayMarkSwift
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The checklist and task glyph, drawn where an item's checkbox marker stands. These
/// read pixels: TextKit's own geometry says the same whether or not anything is drawn.
@MainActor @Suite(.serialized)
struct RelayMarkEditorChecklistGlyphTests {
    typealias Paper = RelayMarkEditorTaskDraftTests.Paper
    static let shapes: [RelayMarkTaskGlyph.Shape] = [.open, .dashed, .half, .done, .cancelled]
    static func entity(_ index: Int) -> String { String(format: "5b0f3c1e-6a7d-4e8f-9a0b-%012d", index) }

    static func item(_ title: String, checked: Bool = false, entity: String? = nil, nested: [[String: Any]] = []) -> [String: Any] {
        ["type": "taskItem", "attrs": ["checked": checked, "entityId": entity as Any? ?? NSNull()],
         "content": [["type": "paragraph", "content": [["type": "text", "text": title]]]]
            + (nested.isEmpty ? [] : [["type": "taskList", "content": nested]])]
    }
    static func list(_ type: String, _ titles: [String]) -> [String: Any] {
        ["type": type, "content": titles.map { ["type": "listItem", "content": [["type": "paragraph", "content": [["type": "text", "text": $0]]]]] }]
    }
    static let empty: [String: Any] = ["type": "taskItem", "attrs": ["checked": false, "entityId": NSNull()], "content": [["type": "paragraph"]]]

    /// A plain unticked and a plain ticked item, then one linked item in each status.
    static let everyStatus: [[String: Any]] = [["type": "taskList", "content":
        [item("Plain"), item("Plain ticked", checked: true)] + zip(["To do", "Backlog", "In progress", "Done", "Cancelled"], 0...).map {
            item($0, checked: $1 == 3, entity: entity($1))
        }]]

    /// A picture at two pixels a point, top row first.
    struct Picture: Equatable {
        let width: Int, height: Int, bytes: [UInt8]
        let image: CGImage
        static func == (a: Self, b: Self) -> Bool { a.width == b.width && a.bytes == b.bytes }
        private init(width: Int, height: Int, bytes: [UInt8], image: CGImage) {
            self.width = width; self.height = height; self.bytes = bytes; self.image = image
        }
        /// The top 390 by 420 points a layer draws.
        @MainActor init(_ layer: CALayer, background: CGFloat) throws {
            let width = 780, height = 840
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            image = try bytes.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(gray: background, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.scaleBy(x: 2, y: 2)
                context.translateBy(x: 0, y: 420)
                context.scaleBy(x: 1, y: -1)
                layer.render(in: context)
                return try #require(context.makeImage())
            }
            self.width = width; self.height = height; self.bytes = bytes
        }
        /// The bytes of a part, in points.
        func part(_ rect: CGRect) -> [UInt8] {
            let box = CGRect(x: rect.minX * 2, y: rect.minY * 2, width: rect.width * 2, height: rect.height * 2).integral
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            return (Int(box.minY)..<Int(box.maxY)).flatMap { y in bytes[(y * width + Int(box.minX)) * 4..<(y * width + Int(box.maxX)) * 4] }
        }
        /// Where a colour the predicate picks was drawn, in points.
        func bounds(_ matches: (_ red: Int, _ green: Int, _ blue: Int) -> Bool) -> CGRect {
            var found = CGRect.null
            for y in 0..<height { for x in 0..<width {
                let at = (y * width + x) * 4
                guard matches(Int(bytes[at]), Int(bytes[at + 1]), Int(bytes[at + 2])) else { continue }
                found = found.union(CGRect(x: Double(x) / 2, y: Double(y) / 2, width: 0.5, height: 0.5))
            } }
            return found
        }
        var green: CGRect { bounds { $1 > $0 + 60 && $1 > $2 + 40 } }
        var ink: CGRect { bounds(Self.isInk) }
        /// The same measures inside a part.
        func within(_ rect: CGRect, _ measure: (Self) -> CGRect) -> CGRect {
            let box = CGRect(x: rect.minX * 2, y: rect.minY * 2, width: rect.width * 2, height: rect.height * 2).integral
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            return measure(Picture(width: Int(box.width), height: Int(box.height), bytes: part(rect), image: image)).offsetBy(dx: box.minX / 2, dy: box.minY / 2)
        }
        /// The first thing drawn from the left, up to a blank gap of a point and a half.
        var leading: CGRect {
            let all = bounds(Self.isInk)
            guard !all.isNull else { return all }
            var end = all.minX, x = all.minX
            while x < all.maxX && x - end < 1.5 {
                if within(CGRect(x: x, y: 0, width: 0.5, height: CGFloat(height) / 2), \.ink).isNull == false { end = x + 0.5 }
                x += 0.5
            }
            return within(CGRect(x: all.minX, y: 0, width: end - all.minX, height: CGFloat(height) / 2), \.ink)
        }
        static func isInk(_ red: Int, _ green: Int, _ blue: Int) -> Bool { red < 245 || green < 245 || blue < 245 }
        var red: CGRect { bounds { $0 > $1 + 60 && $0 > $2 + 60 } }
        var dark: CGRect { bounds { $0 < 110 && $1 < 110 && $2 < 110 } }
    }

    #if os(macOS)
    final class Page: NSView { override var isFlipped: Bool { true } }
    /// Hands out a test's own events: reading the app's queue would stop the test process's run loop.
    final class Window: NSWindow {
        var later: [NSEvent] = []
        override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode, dequeue: Bool) -> NSEvent? {
            guard let next = later.firstIndex(where: { mask.contains(NSEvent.EventTypeMask(rawValue: 1 << $0.type.rawValue)) }) else { return nil }
            return dequeue ? later.remove(at: next) : later[next]
        }
    }
    #endif

    /// A paper in a window of its own.
    @MainActor final class Shown {
        let paper: Paper
        #if os(macOS)
        let window = Window(contentRect: CGRect(x: 0, y: 0, width: 390, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
        #else
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 420))
        #endif

        init(_ blocks: [[String: Any]], stock: Bool = false, dark: Bool = false,
             status: ((String, Bool) -> RelayMarkTaskGlyph?)? = nil) throws {
            paper = try Paper(blocks)
            // TextKit's own fragments for everything, as before linked items drew a status.
            if stock {
                paper.view.textLayoutManager?.delegate = nil
                paper.view.replaceAllText(NSAttributedString())
                paper.view.paper.renderedRevision = nil
            }
            paper.editor.linkedTaskStatus = status
            paper.view.frame = CGRect(x: 0, y: 0, width: 390, height: 420)
            #if os(macOS)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let host = Page(frame: paper.view.frame)
            host.wantsLayer = true
            window.contentView = host
            host.addSubview(paper.view)
            #else
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            paper.view.backgroundColor = .clear
            window.addSubview(paper.view)
            window.isHidden = false
            #endif
            paper.coordinator.update(paper.view)
            settle()
        }

        func settle() {
            for _ in 0..<3 {
                #if os(macOS)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                #else
                window.layoutIfNeeded()
                #endif
                CATransaction.flush()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }

        func picture(background: CGFloat = 1) throws -> Picture {
            settle()
            #if os(macOS)
            return try Picture(#require(window.contentView?.layer), background: background)
            #else
            return try Picture(paper.view.layer, background: background)
            #endif
        }

        /// An item's first line across the paper, in points from the paper's top.
        func row(_ index: Int) throws -> CGRect { try row(at: paper.editor.nativeTaskItems[index].firstParagraphRange.location) }
        func row(at offset: Int) throws -> CGRect {
            let manager = try #require(paper.view.textLayoutManager), content = try #require(manager.textContentManager)
            manager.ensureLayout(for: manager.documentRange)
            let start = try #require(content.location(content.documentRange.location, offsetBy: offset))
            let fragment = try #require(manager.textLayoutFragment(for: start)), line = try #require(fragment.textLineFragments.first)
            #if os(macOS)
            let top = paper.view.textContainerOrigin.y
            #else
            let top = paper.view.textContainerInset.top
            #endif
            return CGRect(x: 0, y: top + fragment.layoutFragmentFrame.minY + line.typographicBounds.minY, width: 390, height: line.typographicBounds.height)
        }

        func setFont(size: CGFloat) {
            let storage = paper.view.paperStorage
            paper.view.performPaperEdit {
                storage.addAttribute(.font, value: PlatformFont.systemFont(ofSize: size), range: NSRange(location: 0, length: storage.length))
            }
            #if os(macOS)
            // The clip AppKit draws the text in takes the view's new height on the next layout.
            paper.view.sizeToFit()
            settle()
            paper.view.needsLayout = true
            #endif
            settle()
        }

        func close() {
            paper.retire()
            #if os(macOS)
            window.close()
            #else
            window.isHidden = true
            #endif
        }
    }

    static func status(tint: RelayMarkTaskGlyph.Tint = .red) -> (String, Bool) -> RelayMarkTaskGlyph? {
        { id, _ in Int(id.suffix(12)).map { .init(shapes[$0], tint: tint) } }
    }

    static func ownFragments(_ shown: Shown) -> Int {
        var count = 0
        shown.paper.view.textLayoutManager?.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
            count += fragment is RelayChecklistFragment ? 1 : 0
            return true
        }
        return count
    }

    // Bug caught: a linked Task's status lost from the paper, plain items keeping the
    // system's checkbox beside them, or the drawing moving or restyling titles.
    @Test("Every checklist item draws its glyph in its marker, and its title is unchanged")
    func everyStatusIsDrawn() throws {
        let stock = try Shown(Self.everyStatus, stock: true), shown = try Shown(Self.everyStatus, status: Self.status())
        defer { stock.close(); shown.close() }
        #expect(Self.ownFragments(stock) == 0 && Self.ownFragments(shown) == 7)
        let before = try stock.picture(), after = try shown.picture()
        #expect(before.dark.width > 80, "the paper drew nothing to compare")
        var glyphs: [[UInt8]] = []
        for index in 0..<7 {
            let row = try shown.row(index)
            #expect(try row == stock.row(index))
            let (marker, title) = row.divided(atDistance: 38, from: .minXEdge)
            // Drawing translucent text beside a clip rounds its colour differently, by up to 3 in 255.
            #expect(zip(before.part(title), after.part(title)).allSatisfy { abs(Int($0) - Int($1)) <= 3 }, "title \(index)")
            #expect(before.part(marker) != after.part(marker), "marker \(index)")
            #expect(!glyphs.contains(after.part(marker)), "item \(index) looks like another")
            glyphs.append(after.part(marker))
            // No glyph has black in it and an unticked checkbox is black: none of it shows beneath.
            let left = after.part(marker)
            #expect(!stride(from: 0, to: left.count, by: 4).contains { left[$0] < 100 && left[$0 + 1] < 100 }, "a checkbox under \(index)")
        }
        // The plain two: a neutral ring, then the green disc of a done Task.
        let plain = try after.within(shown.row(0), \.leading), ticked = try after.within(shown.row(1), \.leading)
        #expect(after.within(plain, \.green).isNull && after.within(plain, \.red).isNull && abs(plain.width - 18) <= 1, "\(plain)")
        #expect(after.within(ticked, \.green).insetBy(dx: -1, dy: -1).contains(ticked) && abs(ticked.width - 18) <= 1, "\(ticked)")
        #expect(shown.paper.view.textLayoutManager != nil)
    }

    /// Lays out a checkbox, then says its marker is another one.
    final class OtherMarker: NSTextList {
        nonisolated(unsafe) static var changed = false
        override func marker(forItemNumber number: Int) -> String { Self.changed ? "?" : super.marker(forItemNumber: number) }
    }

    // Bug caught: an item with no marker at all where the system lays one out in a way the glyph cannot follow.
    @Test("Where the marker is not found the system's checkbox shows")
    func fallback() throws {
        OtherMarker.changed = false
        defer { OtherMarker.changed = false }
        let blocks = [["type": "taskList", "content": [Self.item("Call Ana")]]] as [[String: Any]]
        let stock = try Shown(blocks, stock: true), shown = try Shown(blocks); defer { stock.close(); shown.close() }
        let storage = shown.paper.view.paperStorage, style = NSMutableParagraphStyle()
        style.setParagraphStyle(try #require(storage.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle))
        style.textLists = [OtherMarker(markerFormat: .untickedItem, options: 0)]
        shown.paper.view.performPaperEdit { storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: storage.length)) }
        try #require(Self.ownFragments(shown) == 1)
        try #require(try shown.picture() != stock.picture())
        OtherMarker.changed = true
        #if os(macOS)
        func display(_ view: NSView) { view.needsDisplay = true; view.subviews.forEach(display) }
        display(shown.paper.view)
        #else
        shown.paper.view.setNeedsDisplay()
        #endif
        #expect(try shown.picture() == stock.picture())
    }

    nonisolated static let sizes: [CGFloat] = [15, 16, 17, 19, 20, 21, 23, 24, 28, 30, 33, 36, 40, 47, 53]

    // Bug caught: checklist lines taller than the list lines beside them, or linked, plain
    // and empty items with glyphs of different sizes, or sizes that jump as the text grows.
    @Test("At every text size all glyphs have one diameter and no line grows", arguments: sizes)
    func oneSizeAndLineHeight(size: CGFloat) throws {
        let blocks: [[String: Any]] = [["type": "taskList", "content": [Self.item("Linked", entity: Self.entity(3)), Self.item("Ticked", checked: true),
            Self.item("Plain"), Self.empty, Self.item("Last")]], Self.list("bulletList", ["Bullet"]), Self.list("orderedList", ["Number"])]
        let shown = try Shown(blocks, status: Self.status()), stock = try Shown(blocks, stock: true)
        defer { shown.close(); stock.close() }
        shown.setFont(size: size); stock.setFont(size: size)
        let text = shown.paper.view.paperStorage.string as NSString
        let bullet = try shown.row(at: text.range(of: "Bullet").location), number = try shown.row(at: text.range(of: "Number").location)
        #expect(bullet.height == number.height)
        for index in 0..<5 {
            #expect(try shown.row(index) == stock.row(index), "item \(index)")
            #expect(try shown.row(index).height == bullet.height, "item \(index)")
            if index > 0 { #expect(try shown.row(index).minY - shown.row(index - 1).minY == number.minY - bullet.minY, "item \(index)") }
        }
        let picture = try shown.picture(), expected = min(size * 1.2, bullet.height)
        var widths: [CGFloat] = []
        for index in 0..<4 where try shown.row(index).maxY <= 420 {
            let row = try shown.row(index)
            let glyph = picture.within(row, \.leading), title = picture.within(CGRect(x: glyph.maxX + 0.5, y: row.minY, width: 300, height: row.height), \.ink)
            #expect(index == 3 ? title.isNull : title.minX - glyph.maxX >= 3, "\(glyph) \(title)")
            #expect(abs(glyph.midY - row.midY) <= 1, "\(glyph) \(row)")
            widths.append(glyph.width)
        }
        try #require(widths.count >= 3)
        #expect(widths.allSatisfy { abs($0 - expected) <= 1.5 }, "\(widths), not \(expected)")
    }

    /// Every character's place, in container coordinates: where the caret goes and a tap lands.
    static func carets(_ shown: Shown) throws -> [CGRect] {
        let manager = try #require(shown.paper.view.textLayoutManager), content = try #require(manager.textContentManager)
        manager.ensureLayout(for: manager.documentRange)
        return try (0..<shown.paper.view.paperStorage.length).map { offset in
            let start = try #require(content.location(content.documentRange.location, offsetBy: offset))
            let range = try #require(NSTextRange(location: start, end: content.location(start, offsetBy: 1)))
            var place = CGRect.null
            manager.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in place = frame; return false }
            return place
        }
    }

    // Bug caught: a ticked title further right than an unticked one, a title touching its
    // glyph or number, or a wrapped line starting left of the title above it.
    @Test("At every text size titles share a column clear of their markers", arguments: sizes)
    func titleColumns(size: CGFloat) throws {
        let wrapping = "HHH HHH HHH HHH HHH HHH HHH HHH HHH HHH HHH"
        let lists: [(blocks: [String: Any], items: Int)] = [
            (["type": "taskList", "content": [Self.item("HHH"), Self.item("HHH", checked: true), Self.item("HHH", entity: Self.entity(2)), Self.item("HHH", checked: true, entity: Self.entity(3))]], 4),
            (Self.list("bulletList", ["HHH", "HHH"]), 2), (Self.list("orderedList", Array(repeating: "HHH", count: 28)), 28),
        ]
        for (blocks, items) in lists {
            let shown = try Shown([blocks], status: Self.status()), stock = try Shown([blocks], stock: true)
            defer { shown.close(); stock.close() }
            shown.setFont(size: size); stock.setFont(size: size)
            let carets = try Self.carets(shown), before = try Self.carets(stock), titles = (0..<items).map { carets[$0 * 4].minX }
            #expect(Set(titles).count == 1, "\(titles)")
            #expect(zip(carets, before).allSatisfy { $0.minY == $1.minY && $0.height == $1.height }, "a line moved or grew")
            #expect(titles[0] >= 36)
            // At the paper's own size TextKit's column already clears every marker.
            if size == 15 { #expect(carets == before) }
            let picture = try shown.picture()
            // A phone's text view leaves the last rows, near its home indicator, out of a picture.
            for index in [0, 1, 2, 3, 9, 10] where try index < items && shown.row(at: index * 4).maxY <= 350 {
                let row = try shown.row(at: index * 4), left = shown.paper.view.paperOrigin.x + titles[0]
                let marker = picture.within(CGRect(x: 0, y: row.minY, width: left - 1, height: row.height), \.ink)
                // Less a point the column is rounded down by, and the soft edge of the drawing.
                #expect(left - marker.maxX >= size * (items == 28 ? 0.25 : 0.4) - 1.6, "item \(index): \(marker), title at \(left)")
            }
        }
        // The widest two-digit number, and a wrapped title, whose later lines start where it does.
        let numbered = try Shown([["type": "orderedList", "attrs": ["start": 28], "content": (Self.list("orderedList", [wrapping, "HHH"])["content"] as Any)]]); defer { numbered.close() }
        numbered.setFont(size: size)
        let carets = try Self.carets(numbered), first = carets[0], later = try #require(carets.first { $0.minY > first.minY })
        #expect(later.minX == first.minX && carets[wrapping.utf16.count + 1].minX == first.minX)
        let row = try numbered.row(at: 0), left = numbered.paper.view.paperOrigin.x + first.minX
        let marker = try numbered.picture().within(CGRect(x: 0, y: row.minY, width: left - 1, height: row.height), \.ink)
        #expect(marker.width > size && left - marker.maxX >= size * 0.25 - 1.6, "\(marker), title at \(left)")
    }

    // Bug caught: a wider column that leaves the caret, a tap or a selection where TextKit's own column was.
    @Test("The caret and taps follow a title in a wider column")
    func caretInAWiderColumn() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("HHH", nested: [Self.item("HHH", checked: true)]), Self.empty]], Self.list("orderedList", ["HHH"])]); defer { shown.close() }
        shown.setFont(size: 30)
        let view = shown.paper.view, picture = try shown.picture(), carets = try Self.carets(shown), stock = [36, 72, 36, 36] as [CGFloat]
        for (index, offset) in [0, 4, 8, 9].enumerated() {
            let row = try shown.row(at: offset), x = view.paperOrigin.x + carets[offset].minX
            #expect(carets[offset].minX > stock[index] + 5, "\(offset)")
            guard offset != 8 else { continue }
            let title = picture.within(CGRect(x: x - 1, y: row.minY, width: 200, height: row.height), \.ink)
            #expect(abs(title.minX - x) <= 4 && title.width > 40, "\(offset): \(title) \(x)")
            for letter in 0..<3 {
                let point = CGPoint(x: view.paperOrigin.x + carets[offset + letter].minX + 2, y: row.midY)
                #if os(macOS)
                #expect(view.characterIndexForInsertion(at: point) == offset + letter)
                #else
                #expect(try view.offset(from: view.beginningOfDocument, to: #require(view.closestPosition(to: point))) == offset + letter)
                #endif
            }
        }
        shown.paper.place(12)
        shown.paper.type("x")
        #expect(try Self.carets(shown)[9].minX == carets[9].minX)
        let (glyph, title) = try places(shown, 1), tap = try #require(view.checklistTap)
        #expect(!tap.toggle(at: CGPoint(x: title.x - 3, y: title.y)))
        #expect(tap.toggle(at: CGPoint(x: glyph.x + 16, y: glyph.y)) && !shown.paper.editor.nativeTaskItems[1].checked)
    }

    // Bug caught: a status changed elsewhere staying drawn as it was until the
    // paper is edited, or a change rendering the paper's text again.
    @Test("A status change redraws the glyph and never the text")
    func statusChangeIsARedraw() throws {
        var shape = RelayMarkTaskGlyph.Shape.open, asked = 0
        let blocks = [["type": "taskList", "content": [Self.item("Call Ana", entity: Self.entity(0))]]] as [[String: Any]]
        let shown = try Shown(blocks) { _, _ in asked += 1; return .init(shape, tint: .red) }; defer { shown.close() }
        let open = try shown.picture()
        var edits = 0
        let observer = NotificationCenter.default.addObserver(forName: NSTextStorage.didProcessEditingNotification,
            object: shown.paper.view.paperStorage, queue: nil) { _ in MainActor.assumeIsolated { edits += 1 } }
        defer { NotificationCenter.default.removeObserver(observer) }
        shape = .done
        shown.paper.editor.linkedTasksChanged()
        asked = 0
        shown.paper.coordinator.update(shown.paper.view)
        shown.settle()
        // Taking a picture can draw a stale view again; the screen's own pass must have.
        #expect(asked == 1, "the change was not drawn")
        let done = try shown.picture()
        let fresh = try Shown(blocks) { _, _ in .init(.done, tint: .red) }; defer { fresh.close() }
        #expect(done != open)
        #expect(try done == fresh.picture())
        #expect(edits == 0, "the text was rendered again")
    }

    // Bug caught: a glyph keeping the light appearance's colours after the paper turns dark.
    @Test("The glyph follows the appearance")
    func appearanceChange() throws {
        let shown = try Shown(Self.everyStatus, status: Self.status(tint: .neutral)), dark = try Shown(Self.everyStatus, dark: true, status: Self.status(tint: .neutral))
        defer { shown.close(); dark.close() }
        let light = try shown.picture(background: 0)
        #if os(macOS)
        shown.window.appearance = NSAppearance(named: .darkAqua)
        #else
        shown.window.overrideUserInterfaceStyle = .dark
        #endif
        let turned = try shown.picture(background: 0)
        #expect(turned != light)
        #expect(try turned == dark.picture(background: 0))
    }

    // Bug caught: the glyph left of a Hebrew title, whose checkbox stands on the right.
    @Test("In a right-to-left item the glyph stands on the right")
    func rightToLeft() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("שלום עולם", entity: Self.entity(3))]]], status: Self.status())
        defer { shown.close() }
        let picture = try shown.picture()
        #expect(picture.red.width > 10 && picture.red.minX > picture.dark.maxX && picture.red.minX > 300, "\(picture.red) \(picture.dark)")
    }

    // Bug caught: a nested or wrapped item's glyph in the outer column, or centred on all its lines.
    @Test("A nested, wrapped item's glyph stands in its own marker's column on its first line")
    func nestedAndWrapped() throws {
        let long = "Buy flowers for the table by the door before anyone arrives on Sunday morning"
        func blocks(_ entity: String?) -> [[String: Any]] {
            [["type": "taskList", "content": [Self.item("Outer", nested: [Self.item(long, entity: entity)])]]]
        }
        let shown = try Shown(blocks(Self.entity(3)), status: Self.status()), plain = try Shown(blocks(nil), stock: true)
        defer { shown.close(); plain.close() }
        let row = try shown.row(1), glyph = try shown.picture().red, stock = try plain.picture()
        try #require(abs(glyph.midY - row.midY) <= 1 && glyph.height < 20, "\(glyph) \(row)")
        // The plain checkbox's own ink, left of the nested title.
        let marker = (Int(glyph.minX)..<Int(glyph.maxX)).filter { x in
            stock.part(CGRect(x: CGFloat(x), y: row.minY, width: 1, height: row.height)).contains { $0 < 128 }
        }
        try #require(glyph.minX > 38 && marker.count > 2, "\(glyph)")
        #expect(abs(CGFloat(marker.first! + marker.last! + 1) / 2 - glyph.midX) <= 1.5, "\(marker) \(glyph)")
    }

    // Bug caught: a status only sighted people get, since the glyph is drawn and never read.
    @Test("VoiceOver hears a linked item's status")
    func statusIsSpoken() throws {
        let shown = try Shown(Self.everyStatus, status: Self.status()); defer { shown.close() }
        let heard = shown.paper.editor.nativeTaskItems.dropFirst(2).map { item in
            shown.paper.place(item.firstParagraphRange.location + 1)
            return shown.paper.view.accessibilityCustomContent.map(\.value).joined()
        }
        #expect(heard == ["Task, to do", "Task, backlog", "Task, in progress", "Task, done", "Task, cancelled"])
    }

    /// Where an item's glyph and the start of its title are, read from the picture.
    func places(_ shown: Shown, _ index: Int) throws -> (glyph: CGPoint, title: CGPoint) {
        let row = try shown.row(index), picture = try shown.picture(), glyph = picture.within(row, \.leading)
        let title = picture.within(CGRect(x: glyph.maxX + 0.5, y: row.minY, width: 300, height: row.height), \.ink)
        return (CGPoint(x: glyph.midX, y: glyph.midY), CGPoint(x: title.minX + 1, y: row.midY))
    }

    // Bug caught: a glyph that looks like a button and does nothing, or a tap meant for
    // the title ticking the item, or a tick Undo cannot take back.
    @Test("A tap on the glyph ticks the item and one on the title does not")
    func tapToggles() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("First"), Self.empty, Self.item("Outer", nested: [Self.item("Inner")]), Self.item("Last")]],
                               Self.list("bulletList", ["Bullet"])])
        defer { shown.close() }
        let tap = try #require(shown.paper.view.checklistTap)
        func checked() -> [Bool] { shown.paper.editor.nativeTaskItems.map(\.checked) }
        for index in 0..<5 {
            let (glyph, title) = try places(shown, index)
            if index != 1 {
                #expect(!tap.toggle(at: title), "title \(index)")
                #expect(!tap.toggle(at: CGPoint(x: title.x - 4, y: title.y)), "beside title \(index)")
            }
            #expect(!checked()[index])
            // Off the glyph's edge still counts: a fingertip is wider than it.
            #expect(tap.toggle(at: CGPoint(x: glyph.x - 14, y: glyph.y + 8)), "\(index)")
            #expect(checked() == (0..<5).map { $0 == index }, "\(index)")
            #expect(try tap.toggle(at: places(shown, index).glyph))
            #expect(!checked().contains(true))
        }
        #expect(try tap.toggle(at: places(shown, 0).glyph))
        shown.paper.view.undoManager?.undo()
        #expect(!checked()[0])
        shown.paper.view.undoManager?.redo()
        #expect(checked()[0])
        let bullet = try shown.row(at: (shown.paper.view.paperStorage.string as NSString).range(of: "Bullet").location)
        #expect(!tap.toggle(at: CGPoint(x: 17, y: bullet.midY)))
    }

    // Bug caught: Undo unticking the item in the document while the paper goes on showing it ticked.
    @Test("Undo and Redo of a tick show in the paper", arguments: [false, true], [false, true])
    func undoIsShown(stock: Bool, host: Bool) throws {
        let blocks = [["type": "taskList", "content": [Self.item("First"), Self.item("Second")] + (0..<38).map { Self.item("Item \($0)") }]] as [[String: Any]]
        let shown = try Shown(blocks, stock: stock); defer { shown.close() }
        let paper = shown.paper, offset = paper.editor.nativeTaskItems[1].firstParagraphRange.location
        func step(_ change: () -> Void) throws -> Picture {
            change()
            // A host's own button changes the session; SwiftUI then updates the view.
            if host { paper.coordinator.update(paper.view) }
            return try shown.picture()
        }
        let open = try shown.picture()
        #expect(paper.view.onTaskCheckbox?(offset) == true)
        let ticked = try shown.picture()
        try #require(open != ticked)
        #expect(try step { host ? paper.editor.undo() : paper.view.undoManager?.undo() } == open)
        #expect(try step { host ? paper.editor.redo() : paper.view.undoManager?.redo() } == ticked)
    }

    // Bug caught: a host's Undo button changing the document while the paper keeps what the
    // person last did in it, because SwiftUI had stopped watching the text.
    @Test("A host's Undo shows after a tick or typing in the paper", arguments: [false, true])
    func hostUndoIsShown(typing: Bool) throws {
        let paper = try Paper([["type": "taskList", "content": [Self.item("First"), Self.item("Second")]]]), editor = paper.editor
        let root = RelayMarkEditorView(session: editor, accessibilityLabel: "Paper").frame(width: 390, height: 400)
        let frame = CGRect(x: 0, y: 0, width: 390, height: 420)
        #if os(macOS)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        func find(_ view: NSView) -> CollaborationTextView? { view as? CollaborationTextView ?? view.subviews.lazy.compactMap(find).first }
        #else
        let controller = UIHostingController(rootView: root), window = UIWindow(frame: frame)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        let host: UIView = controller.view
        func find(_ view: UIView) -> CollaborationTextView? { view as? CollaborationTextView ?? view.subviews.lazy.compactMap(find).first }
        #endif
        func settle() {
            for _ in 0..<5 {
                #if os(macOS)
                host.layoutSubtreeIfNeeded()
                #else
                window.layoutIfNeeded()
                #endif
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            }
        }
        settle()
        let view = try #require(find(host)), before = NSAttributedString(attributedString: view.paperStorage)
        let offset = editor.nativeTaskItems[1].firstParagraphRange.location
        if typing {
            #if os(macOS)
            view.setSelectedRange(NSRange(location: offset, length: 0))
            view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            #else
            view.selectedRange = NSRange(location: offset, length: 0)
            view.insertText("x")
            #endif
        } else { #expect(view.onTaskCheckbox?(offset) == true) }
        settle()
        try #require(view.paperStorage != before)
        editor.undo()
        settle()
        #expect(view.paperStorage.string == before.string)
        let marker = (view.paperStorage.attribute(.paragraphStyle, at: offset, effectiveRange: nil) as? NSParagraphStyle)?.textLists.last?.markerFormat
        #expect(marker == .untickedItem)
    }

    // Bug caught: ticking a linked item in the document behind its Task's back.
    @Test("A tap on a linked item's glyph asks the host")
    func tapOnLinkedItem() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("Linked", entity: Self.entity(2))]]], status: Self.status()); defer { shown.close() }
        var asked: [String?] = []
        shown.paper.editor.onLinkedTaskItem = { asked.append($0.entityID); return true }
        #expect(try #require(shown.paper.view.checklistTap).toggle(at: places(shown, 0).glyph))
        #expect(asked == [Self.entity(2)] && !shown.paper.editor.nativeTaskItems[0].checked)
    }

    // Bug caught: a wrapped item ticked by a tap in the margin beside its later lines, where the caret goes.
    @Test("Only the first line of a wrapped item has the glyph's tap")
    func tapBesideWrappedLines() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item(String(repeating: "flowers for the table ", count: 8))]]]); defer { shown.close() }
        let tap = try #require(shown.paper.view.checklistTap), glyph = try places(shown, 0).glyph, row = try shown.row(0)
        #expect(!tap.toggle(at: CGPoint(x: glyph.x, y: row.maxY + 9)))
        #expect(tap.toggle(at: glyph))
    }

    #if os(macOS)
    /// Clicks or drags as the window server does.
    func mouse(_ shown: Shown, from start: CGPoint, to end: CGPoint? = nil, modifiers: NSEvent.ModifierFlags = []) throws {
        func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: shown.paper.view.convert(point, to: nil), modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: shown.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        // The text view follows a drag in a loop of its own, asking its window for the events.
        shown.window.later = try end.map { [try event(.leftMouseDragged, $0)] } ?? []
        shown.window.later.append(try event(.leftMouseUp, end ?? start))
        shown.window.sendEvent(try event(.leftMouseDown, start))
        while !shown.window.later.isEmpty { shown.window.sendEvent(shown.window.later.removeFirst()) }
        shown.settle()
    }

    // Bug caught: the click never reaching the glyph, moving the caret too, or a selection
    // dragged from the margin ticking the item it started beside.
    @Test("A click ticks; a drag, a Shift-click and a click on the title select")
    func clicks() throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("First item"), Self.item("Second item")]]]); defer { shown.close() }
        let view = shown.paper.view, places = try places(shown, 0)
        func checked() -> Bool { shown.paper.editor.nativeTaskItems[0].checked }
        shown.window.orderFront(nil)
        shown.settle()
        shown.window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: 15, length: 0))
        try mouse(shown, from: places.glyph)
        #expect(checked() && view.selectedRange() == NSRange(location: 15, length: 0))
        try mouse(shown, from: places.glyph)
        #expect(!checked())
        try mouse(shown, from: places.title)
        #expect(!checked() && view.selectedRange().location <= 1)
        view.setSelectedRange(NSRange(location: 15, length: 0))
        try mouse(shown, from: places.glyph, to: CGPoint(x: places.title.x + 40, y: places.title.y))
        #expect(!checked() && view.selectedRange().length > 0, "\(view.selectedRange())")
        view.setSelectedRange(NSRange(location: 15, length: 0))
        try mouse(shown, from: places.glyph, modifiers: .shift)
        #expect(!checked() && view.selectedRange() == NSRange(location: 0, length: 15), "\(view.selectedRange())")
    }
    #else
    // Bug caught: every tap that places the caret waiting for the glyph's, or a scroll or
    // selection drag held up by it, or the text view answering a tap on a glyph as well.
    @Test("The text view's own taps wait for the glyph's and nothing else does")
    func tapAmongTheTextViewsOwn() throws {
        let shown = try Shown(Self.everyStatus); defer { shown.close() }
        let all = shown.paper.view.gestureRecognizers ?? [], tap = try #require(all.first { $0.name == RelayChecklistTap.name })
        let others = all.filter { $0 !== tap }
        let waiting = others.filter { tap.delegate?.gestureRecognizer?(tap, shouldBeRequiredToFailBy: $0) == true }
        #expect(waiting.count > 1 && waiting.allSatisfy { $0 is UITapGestureRecognizer }, "\(others)")
        #expect(!waiting.contains(shown.paper.view.panGestureRecognizer))
        #expect(others.allSatisfy { tap.delegate?.gestureRecognizer?(tap, shouldRecognizeSimultaneouslyWith: $0) != true })
        #expect(tap.cancelsTouchesInView)
    }
    #endif

    // Bug caught: a paper shown read-only that can be ticked.
    @Test("A paper that cannot be edited is not ticked")
    func readOnly() throws {
        let shown = try Shown(Self.everyStatus); defer { shown.close() }
        let glyph = try places(shown, 0).glyph, tap = try #require(shown.paper.view.checklistTap)
        shown.paper.view.isPaperEditable = false
        #expect(!tap.toggle(at: glyph))
        shown.paper.view.isPaperEditable = true
        #expect(tap.toggle(at: glyph))
    }

    // Bug caught: a read paper showing the system's checkboxes beside an edited one's glyphs,
    // or a glyph hanging in the space the reading style adds between lines.
    @Test("The reading view draws the same two states", arguments: [RelayMarkReadingSettings.TextSize.standard, RelayMarkReadingSettings.TextSize.allCases.last!],
          RelayMarkReadingSettings.LineSpacing.allCases)
    func readingView(size: RelayMarkReadingSettings.TextSize, spacing: RelayMarkReadingSettings.LineSpacing) throws {
        let document = try RelayMarkReadingDocument(RelayMarkSourceCodec.parseDocument("- [ ] HHH\n- [x] HHH\n\nText\n\n- HHH\n- HHH\n", namespace: "reading"),
                                                    source: .edition(id: "list", revision: "1"))
        let shown = RelayMarkReadingTests.Shown(document, settings: .init(textSize: size, lineSpacing: spacing), size: CGSize(width: 390, height: 420))
        shown.settle()
        #if os(macOS)
        // Drawn from the scroll view, whose picture has the page the right way up.
        let picture = try Picture(#require(shown.scroll.layer), background: 1)
        #else
        let picture = try Picture(shown.text.layer, background: 1)
        #endif
        let manager = try #require(shown.text.readingManager)
        manager.ensureLayout(for: manager.documentRange)
        var rows: [CGRect] = [], font: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
            if let line = fragment.textLineFragments.first {
                rows.append(CGRect(x: 0, y: shown.text.containerOrigin.y + fragment.layoutFragmentFrame.minY + line.typographicBounds.minY,
                                   width: 390, height: line.typographicBounds.height))
                font = (line.attributedString.attribute(.font, at: 0, effectiveRange: nil) as? PlatformFont)?.pointSize ?? 0
            }
            return true
        }
        try #require(rows.count == 5)
        #expect(rows[1].minY - rows[0].minY == rows[4].minY - rows[3].minY)
        for index in 0..<2 {
            let glyph = picture.within(rows[index], \.leading)
            let title = picture.within(CGRect(x: glyph.maxX + 0.5, y: rows[index].minY, width: 300, height: rows[index].height), \.ink)
            #expect(abs(glyph.width - font * 1.2) <= 1.5 && abs(glyph.height - glyph.width) <= 1, "\(glyph) \(font)")
            #expect(abs(glyph.midY - title.midY) <= 2, "\(glyph) \(title)")
            #expect(picture.within(glyph, \.green).isNull == (index == 0))
        }
    }

    // Bug caught: a new empty item flashing the system's checkbox, or a linked one
    // whose title was deleted losing its status.
    @Test("An item without a title draws its glyph")
    func emptyItems() throws {
        var linked = Self.empty
        linked["attrs"] = ["checked": false, "entityId": Self.entity(3)] as [String: Any]
        let shown = try Shown([["type": "taskList", "content": [Self.item("First"), linked, Self.item("Last")]]], status: Self.status()); defer { shown.close() }
        var picture = try shown.picture()
        #expect(try abs(picture.within(shown.row(1), \.red).width - 18) <= 1)
        shown.paper.place(5)
        shown.paper.type("\n")
        try #require(shown.paper.titles == ["First", "", "", "Last"])
        picture = try shown.picture()
        #expect(try abs(picture.within(shown.row(1), \.leading).width - 18) <= 1)
        #expect(try abs(picture.within(shown.row(2), \.red).width - 18) <= 1)
        shown.paper.type("Second")
        picture = try shown.picture()
        #expect(try abs(picture.within(shown.row(1), \.leading).width - 18) <= 1)
    }

    /// Writes the before and after pictures a reviewer looks at, when asked to.
    @Test("Pictures for review", .enabled(if: ProcessInfo.processInfo.environment["RELAYMARK_TASK_MARKER_PICTURES"] != nil))
    func pictures() throws {
        let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["RELAYMARK_TASK_MARKER_PICTURES"]))
        #if os(macOS)
        let platform = "macos"
        #else
        let platform = "ios"
        #endif
        let tints: [RelayMarkTaskGlyph.Tint] = [.orange, .neutral, .red, .green, .neutral]
        func save(_ image: CGImage, _ name: String) throws {
            let file = try #require(CGImageDestinationCreateWithURL(folder.appending(path: name) as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(file, image, nil)
            #expect(CGImageDestinationFinalize(file))
        }
        for dark in [false, true] {
            // A checklist beside a bullet and a numbered list of as many lines.
            let words = ["Plain", "Ticked", "In progress", "", "Done", "Last"]
            let checklist: [String: Any] = ["type": "taskList", "content": [Self.item("Plain"), Self.item("Ticked", checked: true),
                Self.item("In progress", entity: Self.entity(2)), Self.empty, Self.item("Done", checked: true, entity: Self.entity(3)), Self.item("Last")]]
            // The numbers pass from one digit to two.
            var numbers = Self.list("orderedList", words.map { $0.isEmpty ? "Line" : $0 })
            numbers["attrs"] = ["start": 7]
            for size in [15, 30, 47] as [CGFloat] {
                let columns = try [checklist, Self.list("bulletList", words.map { $0.isEmpty ? "Line" : $0 }), numbers].map { list in
                    let shown = try Shown([list], dark: dark) { id, _ in Int(id.suffix(12)).map { .init(Self.shapes[$0], tint: tints[$0]) } }
                    defer { shown.close() }
                    shown.setFont(size: size)
                    return try #require(shown.picture(background: dark ? 0.11 : 1).image.cropping(to: CGRect(x: 0, y: 0, width: size * 18, height: size * 22)))
                }
                let context = try #require(CGContext(data: nil, width: columns[0].width * 3, height: columns[0].height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                for (index, column) in columns.enumerated() {
                    context.draw(column, in: CGRect(x: index * column.width, y: 0, width: column.width, height: column.height))
                }
                try save(#require(context.makeImage()), "\(platform)-\(dark ? "dark" : "light")-lists-\(Int(size)).png")
            }
            for before in [true, false] {
                let shown = try Shown(Self.everyStatus, stock: before, dark: dark) { id, _ in
                    Int(id.suffix(12)).map { .init(Self.shapes[$0], tint: tints[$0]) }
                }
                defer { shown.close() }
                let image = try #require(shown.picture(background: dark ? 0.11 : 1).image.cropping(to: CGRect(x: 0, y: 0, width: 440, height: 400)))
                try save(image, "\(platform)-\(dark ? "dark" : "light")-\(before ? "before" : "after").png")
            }
        }
    }
}
