import Foundation
@testable import RelayMarkEditor
@testable import RelayMarkEditorCore
import SwiftUI
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A linked item's Task status, drawn where its checkbox marker stands. These
/// read pixels: TextKit's own geometry says the same whether or not anything is drawn.
@MainActor @Suite(.serialized)
struct RelayMarkEditorLinkedTaskMarkerTests {
    typealias Paper = RelayMarkEditorTaskDraftTests.Paper
    static let shapes: [RelayMarkTaskGlyph.Shape] = [.open, .dashed, .half, .done, .cancelled]
    static func entity(_ index: Int) -> String { String(format: "5b0f3c1e-6a7d-4e8f-9a0b-%012d", index) }

    static func item(_ title: String, checked: Bool = false, entity: String? = nil, nested: [[String: Any]] = []) -> [String: Any] {
        ["type": "taskItem", "attrs": ["checked": checked, "entityId": entity as Any? ?? NSNull()],
         "content": [["type": "paragraph", "content": [["type": "text", "text": title]]]]
            + (nested.isEmpty ? [] : [["type": "taskList", "content": nested]])]
    }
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
        var red: CGRect { bounds { $0 > $1 + 60 && $0 > $2 + 60 } }
        var dark: CGRect { bounds { $0 < 110 && $1 < 110 && $2 < 110 } }
    }

    #if os(macOS)
    final class Page: NSView { override var isFlipped: Bool { true } }
    #endif

    /// A paper in a window of its own.
    @MainActor final class Shown {
        let paper: Paper
        #if os(macOS)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 390, height: 420), styleMask: [.borderless], backing: .buffered, defer: false)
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
            let width = 780, height = 840
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let image = try bytes.withUnsafeMutableBytes { buffer in
                let context = try #require(CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(gray: background, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.scaleBy(x: 2, y: 2)
                context.translateBy(x: 0, y: 420)
                context.scaleBy(x: 1, y: -1)
                #if os(macOS)
                try #require(window.contentView?.layer).render(in: context)
                #else
                paper.view.layer.render(in: context)
                #endif
                return try #require(context.makeImage())
            }
            return Picture(width: width, height: height, bytes: bytes, image: image)
        }

        /// An item's first line across the paper, in points from the paper's top.
        func row(_ index: Int) throws -> CGRect {
            let manager = try #require(paper.view.textLayoutManager), content = try #require(manager.textContentManager)
            let start = try #require(content.location(content.documentRange.location, offsetBy: paper.editor.nativeTaskItems[index].firstParagraphRange.location))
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

    // Bug caught: a linked Task's status lost from the paper, every linked item
    // showing the same checkbox; or the fix restyling plain checklists or moving titles.
    @Test("Each status draws its own glyph in a linked item's marker, and nothing else changes")
    func everyStatusIsDrawn() throws {
        let stock = try Shown(Self.everyStatus, stock: true), shown = try Shown(Self.everyStatus, status: Self.status())
        defer { stock.close(); shown.close() }
        func own(_ shown: Shown) -> Int {
            var count = 0
            shown.paper.view.textLayoutManager?.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
                count += fragment is RelayLinkedTaskFragment ? 1 : 0
                return true
            }
            return count
        }
        #expect(own(stock) == 0 && own(shown) == 5)
        let before = try stock.picture(), after = try shown.picture()
        #expect(before.dark.width > 80, "the paper drew nothing to compare")
        for index in 0..<2 {
            let row = try shown.row(index)
            #expect(before.part(row) == after.part(row), "plain item \(index)")
        }
        var glyphs: [[UInt8]] = []
        for index in 2..<7 {
            let row = try shown.row(index)
            #expect(try row == stock.row(index))
            let (marker, title) = row.divided(atDistance: 38, from: .minXEdge)
            // Drawing translucent text beside a clip rounds its colour differently, by up to 2 in 255.
            #expect(zip(before.part(title), after.part(title)).allSatisfy { abs(Int($0) - Int($1)) <= 2 }, "title \(index)")
            #expect(before.part(marker) != after.part(marker), "marker \(index)")
            #expect(!glyphs.contains(after.part(marker)), "status \(index) looks like another")
            glyphs.append(after.part(marker))
            // The glyphs are red and an unticked checkbox is black: none of it shows beneath.
            let left = after.part(marker)
            #expect(!stride(from: 0, to: left.count, by: 4).contains { left[$0] < 110 && left[$0 + 1] < 110 }, "a checkbox under \(index)")
        }
        #expect(shown.paper.view.textLayoutManager != nil)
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

    // Bug caught: a glyph of one fixed size beside large text, or one so large it covers the title.
    @Test("The glyph grows with the text and stays clear of the title", arguments: [15, 20, 24, 30, 36, 47] as [CGFloat])
    func glyphFollowsTextSize(size: CGFloat) throws {
        let shown = try Shown([["type": "taskList", "content": [Self.item("Call Ana", entity: Self.entity(3))]]], status: Self.status())
        defer { shown.close() }
        shown.setFont(size: size)
        let picture = try shown.picture(), glyph = picture.red, title = picture.dark
        #expect(glyph.maxX < title.minX, "\(glyph) \(title)")
        #expect(glyph.minX >= 0 && abs(glyph.width - glyph.height) <= 1.5, "\(glyph)")
        // At least the checkbox it stands for, at most the design's 18 points beside 15.
        #expect(glyph.width >= size * 0.8 - 1 && glyph.width <= size * RelayMarkTaskGlyph.sizePerPoint + 1.5, "\(glyph)")
        // Between these the space TextKit leaves before the title limits it.
        if size == 15 || size == 36 { #expect(abs(glyph.width - size * 1.2) <= 1.5, "\(glyph)") }
        #expect(try abs(glyph.midY - shown.row(0).midY) <= 1, "\(glyph)")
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
        let shown = try Shown(blocks(Self.entity(3)), status: Self.status()), plain = try Shown(blocks(nil))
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
        for dark in [false, true] {
            for before in [true, false] {
                let shown = try Shown(Self.everyStatus, stock: before, dark: dark) { id, _ in
                    Int(id.suffix(12)).map { .init(Self.shapes[$0], tint: tints[$0]) }
                }
                defer { shown.close() }
                let image = try #require(shown.picture(background: dark ? 0.11 : 1).image.cropping(to: CGRect(x: 0, y: 0, width: 440, height: 400)))
                let url = folder.appending(path: "\(platform)-\(dark ? "dark" : "light")-\(before ? "before" : "after").png")
                let file = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
                CGImageDestinationAddImage(file, image, nil)
                #expect(CGImageDestinationFinalize(file))
            }
        }
    }
}
