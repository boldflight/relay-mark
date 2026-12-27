import Foundation
import Testing
@testable import RelayMarkEditor
@testable import RelayMarkEditorCore
import RelayMarkSwift
#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers
#endif

@Suite("Lists on the clipboard")
@MainActor
struct RelayMarkEditorListClipboardTests {
    typealias Glyphs = RelayMarkEditorChecklistGlyphTests
    typealias Paper = RelayMarkEditorTaskDraftTests.Paper

    static let lists: [[String: Any]] = [
        ["type": "taskList", "content": [Glyphs.item("Open"), Glyphs.item("Done", checked: true, nested: [Glyphs.item("Inner", checked: true)]), Glyphs.item("Last")]],
        Glyphs.list("bulletList", ["Bullet"]), Glyphs.list("orderedList", ["One", "Two"]),
        ["type": "paragraph", "content": [["type": "text", "text": "After"]]]]

    /// What another app reads from the clipboard: the text, and each paragraph's own marker.
    static func read(_ rich: NSAttributedString) -> [String] {
        var lines: [String] = []
        let text = rich.string as NSString
        text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byParagraphs) { line, range, _, _ in
            let style = range.length > 0 ? rich.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle : nil
            lines.append((style?.textLists.map(\.markerFormat.rawValue).joined(separator: " ") ?? "") + "|" + (line ?? ""))
        }
        return lines
    }

    #if os(macOS)
    let pasteboard = NSPasteboard(name: .init("relaymark-lists-\(UUID().uuidString)"))
    func rtf() throws -> NSAttributedString {
        let data = try #require(pasteboard.data(forType: .rtf))
        return try #require(NSAttributedString(rtf: data, documentAttributes: nil))
    }
    var plain: String? { pasteboard.string(forType: .string) }
    func release() { pasteboard.releaseGlobally() }
    #else
    let pasteboard = UIPasteboard.withUniqueName()
    func rtf() throws -> NSAttributedString {
        let data = try #require(pasteboard.data(forPasteboardType: UTType.rtf.identifier))
        return try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil)
    }
    var plain: String? { pasteboard.string }
    func release() { UIPasteboard.remove(withName: pasteboard.name) }
    #endif

    // Bug caught: a checklist arriving in another app with nothing to say what is a
    // checklist item and what is done, because the paper's own marker is a space.
    @Test("Copy and Cut give other apps the system's box and check", arguments: [false, true])
    func copied(cut: Bool) throws {
        let paper = try Paper(Self.lists); defer { paper.retire(); release() }
        paper.view.clipboard = pasteboard
        paper.place(0, length: paper.view.viewLength - 6)
        if cut { paper.view.cut(nil) } else { paper.view.copy(nil) }
        #expect(try Self.read(rtf()) == ["{box}|Open", "{check}|Done", "{disc} {check}|Inner", "{box}|Last", "{disc}|Bullet", "{decimal}.|One", "{decimal}.|Two"])
        // Plain text has no list markers of any kind, as before.
        #expect(plain == "Open\nDone\nInner\nLast\nBullet\nOne\nTwo")
        #expect(paper.view.paperStorage.string.hasSuffix("After") && (paper.view.paperStorage.string.count < 10) == cut)
    }

    // Bug caught: ticks, nesting and numbers flattened into paragraphs when a person
    // copies part of one paper into another.
    @Test("Pasted back into a paper, lists keep their structure, ticks and marks")
    func pastedBack() throws {
        var blocks = Self.lists
        blocks[1] = ["type": "bulletList", "content": [["type": "listItem", "content": [["type": "paragraph", "content": [
            ["type": "text", "text": "A < b "], ["type": "text", "text": "bold", "marks": [["type": "bold"]]],
            ["type": "text", "text": "site", "marks": [["type": "link", "attrs": ["href": "https://example.com/?a=1&b=2"]]]]]]]]]]
        let paper = try Paper(blocks), other = try Paper([["type": "paragraph"]]); defer { paper.retire(); other.retire(); release() }
        paper.view.clipboard = pasteboard
        paper.place(0, length: paper.view.viewLength)
        paper.view.copy(nil)
        other.place(0)
        other.view.clipboard = pasteboard
        other.view.paste(nil)
        other.coordinator.update(other.view)
        #expect(other.editor.nativeTaskItems.map(\.checked) == [false, true, true, false])
        #expect(try Self.markdown(other) == Self.markdown(paper))
        other.editor.undo()
        #expect(other.editor.nativeTaskItems.isEmpty && String(other.editor.text.characters).isEmpty, "one Undo takes the paste back")
    }

    /// `source` copied whole, or the text in `range`, and pasted into `other` at `offset`; `offset` nil pastes where nobody has tapped.
    func paste(_ source: Paper, range: NSRange? = nil, into other: Paper, at offset: Int? = nil) {
        source.view.clipboard = pasteboard
        other.view.clipboard = pasteboard
        source.place(range?.location ?? 0, length: range?.length ?? source.view.viewLength)
        source.view.copy(nil)
        if let offset { other.place(offset) }
        other.view.paste(nil)
        other.coordinator.update(other.view)
    }

    static func paragraph(_ text: String) -> [String: Any] {
        ["type": "paragraph", "content": text.isEmpty ? [] : [["type": "text", "text": text]]]
    }

    // Bug caught: lists arriving as plain paragraphs in a paper that was opened and not yet tapped.
    @Test("Lists paste into a paper nobody has tapped", arguments: ["", "Already here"])
    func untouched(text: String) throws {
        let paper = try Paper(Self.lists), other = try Paper([Self.paragraph(text)])
        defer { paper.retire(); other.retire(); release() }
        let tapped = try Paper([Self.paragraph(text)]); defer { tapped.retire() }
        #expect(other.editor.nativeSelection == nil)
        #if os(macOS)
        let place = other.view.selectedRange().location
        #else
        let place = other.view.selectedRange.location
        #endif
        paste(paper, into: other)
        paste(paper, into: tapped, at: place)
        #expect(other.editor.nativeTaskItems.map(\.checked).suffix(3) == [true, true, false])
        #expect(try Self.markdown(other) == Self.markdown(tapped))
    }

    // Bug caught: rich text keeps one marker for each level of a list, so a nested item took the tick of the first.
    @Test("Every nested item keeps its own tick", arguments: [[false, true, false], [true, false, true]])
    func nestedTicks(ticks: [Bool]) throws {
        let deepest = [Glyphs.item("x", checked: !ticks[0]), Glyphs.item("y", checked: ticks[0])]
        let nested = ticks.enumerated().map { Glyphs.item("n\($0)", checked: $1, nested: $0 == 1 ? deepest : []) }
        let numbered: [String: Any] = ["type": "orderedList", "content": [
            ["type": "listItem", "content": [Self.paragraph("One"), ["type": "taskList", "content": ticks.map { Glyphs.item("o", checked: $0) }]]],
            ["type": "listItem", "content": [Self.paragraph("Two")]]]]
        let paper = try Paper([["type": "taskList", "content": [Glyphs.item("Top", nested: nested), Glyphs.item("Next", checked: true)]], numbered])
        let other = try Paper([Self.paragraph("")])
        defer { paper.retire(); other.retire(); release() }
        paste(paper, into: other, at: 0)
        #expect(try Self.markdown(other) == Self.markdown(paper))
        // Another app reads each item's own box or check.
        #expect(try Self.read(rtf()).map { $0.contains("{check}|") }.prefix(6) == [false, ticks[0], ticks[1], !ticks[0], ticks[0], ticks[2]])
        // And the number after nested ticks, which its own list then starts from.
        let rich = try rtf(), two = (rich.string as NSString).range(of: "Two").location
        let list = try #require((rich.attribute(.paragraphStyle, at: two, effectiveRange: nil) as? NSParagraphStyle)?.textLists.last)
        #expect(list.startingItemNumber == 2)
    }

    // Bug caught: the second nested item going under the first, when the copy starts inside a nested list.
    @Test("A copy that starts in a nested list keeps its items beside each other")
    func fromNested() throws {
        let paper = try Paper([["type": "taskList", "content": [Glyphs.item("Top", nested: [Glyphs.item("a"), Glyphs.item("b", checked: true)]), Glyphs.item("Next")]]])
        let other = try Paper([Self.paragraph("")])
        defer { paper.retire(); other.retire(); release() }
        paste(paper, range: NSRange(location: 4, length: 8), into: other, at: 0)
        #expect(try Self.markdown(other) == "- [ ] a\n- [x] b\n\n- [ ] Next\n")
    }

    // Bug caught: the caret going back into the first pasted paragraph, so typing on splits it.
    @Test("The caret follows a paste", arguments: ["|", "Pasted here:|", "Pasted here:\n|", "|\nBelow", "Before |after"])
    func caret(around: String) throws {
        let place = (around as NSString).range(of: "|").location
        let paper = try Paper([Self.paragraph("Before we go")] + Self.lists.prefix(3))
        let other = try Paper(around.replacingOccurrences(of: "|", with: "").components(separatedBy: "\n").map(Self.paragraph))
        defer { paper.retire(); other.retire(); release() }
        paste(paper, into: other, at: place)
        let end = NSMaxRange((other.view.paperStorage.string as NSString).range(of: "Two"))
        #expect(other.editor.nativeSelection == NSRange(location: end, length: 0))
        #if os(macOS)
        #expect(other.view.selectedRange() == NSRange(location: end, length: 0))
        #else
        #expect(other.view.selectedRange == NSRange(location: end, length: 0))
        #endif
    }

    // Bug caught: the second of two clipboard items going into the first one's opening paragraph.
    @Test("Several clipboard items paste in order")
    func inOrder() async throws {
        let paper = try Paper([Self.paragraph("")]); defer { paper.retire(); release() }
        paper.place(0)
        let paste = try paper.editor.prepareStructuredClipboards(html: ["<p>First</p><ul><li>item</li></ul>", "<p>Second</p>"],
                                                                 capture: paper.editor.captureStructuredPaste())
        try await paper.editor.insertStructuredPaste(paste) { _ in }
        #expect(String(paper.editor.text.characters).replacingOccurrences(of: "\n", with: "") == "FirstitemSecond")
    }

    // Bug caught: a word copied out of a checklist item turning the empty line it is pasted into, into a list.
    @Test("Part of one item pastes as words")
    func partOfALine() throws {
        let paper = try Paper(Self.lists), other = try Paper([["type": "paragraph"]])
        defer { paper.retire(); other.retire(); release() }
        paper.view.clipboard = pasteboard
        paper.place(5, length: 2)
        paper.view.copy(nil)
        other.place(0)
        #expect(try other.view.pasteNatively(rtf()))
        #expect(String(other.editor.text.characters) == "Do" && other.editor.nativeTaskItems.isEmpty)
    }

    // Bug caught: the same loss from the reading view, which shows the same items.
    @Test("The reading view's copy has the box and check")
    func reading() throws {
        defer { release() }
        let document = try RelayMarkReadingDocument(RelayMarkSourceCodec.parseDocument("- [ ] Open\n- [x] Done\n", namespace: "copy"),
                                                    source: .edition(id: "copy", revision: "1"))
        let view = RelayMarkReadingTextView.textKit2()
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 300)
        view.show(document, RelayMarkReadingStyle(settings: .init(), systemSize: .large), images: nil)
        #if os(macOS)
        view.setSelectedRange(NSRange(location: 0, length: view.readingStorage.length))
        #expect(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes))
        #else
        view.clipboard = pasteboard
        view.selectedRange = NSRange(location: 0, length: view.readingStorage.length)
        view.copy(nil)
        #endif
        #expect(try Self.read(rtf()) == ["{box}|Open", "{check}|Done"])
    }

    // Bug caught: a list from a web page, or from the same paper open in a browser, arriving as
    // paragraphs, renumbered or unticked.
    @Test("Lists from a browser stay lists", arguments: [
        // As the web paper's list extensions write a selection, checkboxes included.
        (#"<ul data-type="taskList" data-pm-slice="3 3 []"><li data-checked="false" data-type="taskItem"><label><input type="checkbox"><span></span></label><div><p>Open</p></div></li><li data-checked="true" data-type="taskItem"><label><input type="checkbox" checked="checked"><span></span></label><div><p>Done</p><ul data-type="taskList"><li data-checked="true" data-type="taskItem"><label><input type="checkbox" checked="checked"><span></span></label><div><p>Inner</p></div></li></ul></div></li></ul><ul><li><p><strong>Bold</strong></p><ul><li><p>Sub</p></li></ul></li></ul><ol start="3"><li><p>Three</p></li><li><p>Four</p></li></ol>"#,
         "- [ ] Open\n- [x] Done\n      \n      - [x] Inner\n\n- **Bold**\n  \n  - Sub\n\n3. Three\n4. Four\n"),
        // As a page's own markup reaches the clipboard. Its checkboxes are controls, not text.
        (#"<meta charset="utf-8"><ul class="x"><li>One <a href="https://example.com/">link</a><ul><li>Sub</li></ul></li><li><b>Two</b></li></ul><ol start="3"><li>Three</li><li>Four</li></ol><ul class="contains-task-list"><li class="task-list-item"><input type="checkbox" checked disabled> Ticked</li></ul>"#,
         "- One [link](https://example.com/)\n  \n  - Sub\n- **Two**\n\n3. Three\n4. Four\n\n- Ticked\n")])
    func fromABrowser(html: String, expected: String) throws {
        let paper = try Paper([["type": "paragraph"]]); defer { paper.retire(); release() }
        paper.place(0)
        // The next published engine clears this; then delete the wrapper. A local engine already has the fix.
        try withKnownIssue("engine-40d8338bf7c1 refuses a web checklist's checkboxes") {
            #expect(paper.editor.pasteNatively(range: NSRange(location: 0, length: 0), html: html))
            let pasted = try Self.markdown(paper)
            #expect(pasted == expected)
            paper.editor.undo()
            #expect(String(paper.editor.text.characters).isEmpty, "one Undo takes the paste back")
        } when: {
            html.contains("<label>") && ProcessInfo.processInfo.environment["RELAYMARK_LOCAL_ENGINE"] == nil
        }
    }

    // Bug caught: the marker that Apple's apps also write as text ending up in the item,
    // or the list arriving as paragraphs.
    @Test("Lists from Apple's apps stay lists")
    func fromAnAppleApp() throws {
        let item = { (list: Int, level: Int, marker: String, text: String) in #"\ls\#(list)\ilvl\#(level) {\listtext"# + "\t\(marker)\t}\(text)\\\n" }
        let level = { (format: String, start: Int) in #"{\listlevel\levelnfc23\levelstartat\#(start){\*\levelmarker \{\#(format)\}}{\leveltext\'01\u8226 ;}{\levelnumbers;}}"# }
        let rtf = #"{\rtf1\ansi{\fonttbl\f0\fswiss Helvetica;}{\*\listtable{\list"# + level("disc", 1) + level("disc", 1)
            + #"{\listname ;}\listid1}{\list"# + level("decimal", 3) + #"{\listname ;}\listid2}{\list"# + level("box", 1) + #"{\listname ;}\listid3}{\list"#
            + level("check", 1) + #"{\listname ;}\listid4}}{\*\listoverridetable{\listoverride\listid1\ls1}{\listoverride\listid2\ls2}{\listoverride\listid3\ls3}{\listoverride\listid4\ls4}}\pard\f0\fs24 "#
            + item(1, 0, #"\u8226 "#, "One") + item(1, 1, #"\u8226 "#, "Sub") + #"\pard "# + item(2, 0, "3", "Three") + item(2, 0, "4", "Four")
            + #"\pard "# + item(3, 0, #"\u9744 "#, "Open") + #"\pard "# + item(4, 0, #"\u9745 "#, "Done") + #"\pard After}"#
        let paper = try Paper([["type": "paragraph"]]); defer { paper.retire(); release() }
        #if os(macOS)
        pasteboard.clearContents()
        pasteboard.setData(Data(rtf.utf8), forType: .rtf)
        #else
        pasteboard.items = [[UTType.rtf.identifier: Data(rtf.utf8)]]
        #endif
        paper.view.clipboard = pasteboard
        paper.place(0)
        paper.view.paste(nil)
        #expect(try Self.markdown(paper) == "- One\n  \n  - Sub\n\n3. Three\n4. Four\n\n- [ ] Open\n- [x] Done\n\nAfter\n")
    }

    #if os(macOS)
    // Bug caught: a dragged checklist losing its boxes, though a copied one has them.
    // AppKit asks for a drag's contents through the same call as a copy.
    @Test("A drag out of the paper has the box and check")
    func dragged() throws {
        let paper = try Paper(Self.lists); defer { paper.retire(); release() }
        paper.place(0, length: 9)
        #expect(paper.view.writeSelection(to: pasteboard, types: paper.view.writablePasteboardTypes))
        #expect(try Self.read(rtf()) == ["{box}|Open", "{check}|Done"])
    }
    #else
    private final class Drag: NSObject, UITextDragRequest {
        let dragRange: UITextRange, suggestedItems = [UIDragItem(itemProvider: NSItemProvider(object: "suggested" as NSString))]
        let existingItems: [UIDragItem] = [], isSelected = true
        var dragSession: any UIDragSession { fatalError("not asked for") }
        init(_ range: UITextRange) { dragRange = range }
    }

    // Bug caught: a dragged checklist losing its boxes, though a copied one has them.
    @Test("A drag out of the paper or the reading view has the box and check", arguments: [false, true])
    func dragged(reading: Bool) async throws {
        let paper = try Paper(Self.lists); defer { paper.retire(); release() }
        let reader = RelayMarkReadingTextView.textKit2()
        reader.show(try RelayMarkReadingDocument(RelayMarkSourceCodec.parseDocument("- [ ] Open\n- [x] Done\n\nPlain\n", namespace: "drag"),
                                                 source: .edition(id: "drag", revision: "1")), RelayMarkReadingStyle(settings: .init()), images: nil)
        let view: UITextView & UITextDragDelegate = reading ? reader : paper.view
        #expect(view.textDragDelegate === view, "UIKit asks the view itself")
        func items(_ range: NSRange) throws -> (Drag, [UIDragItem]) {
            let start = try #require(view.position(from: view.beginningOfDocument, offset: range.location))
            let end = try #require(view.position(from: start, offset: range.length))
            let request = Drag(try #require(view.textRange(from: start, to: end)))
            return (request, try #require(view.textDraggableView?(view, itemsForDrag: request)))
        }
        let provider = try #require(items(NSRange(location: 0, length: 9)).1.first).itemProvider
        let data = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, any Error>) in
            provider.loadDataRepresentation(forTypeIdentifier: UTType.flatRTFD.identifier) { data, error in
                done.resume(with: data.map(Result.success) ?? .failure(error ?? CocoaError(.fileReadUnknown)))
            }
        }
        let rich = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil)
        #expect(Self.read(rich) == ["{box}|Open", "{check}|Done"])
        // Text without a checklist drags as UIKit suggests.
        let plain = (view.text as NSString).range(of: reading ? "Plain" : "After"), (request, suggested) = try items(plain)
        #expect(suggested == request.suggestedItems)
    }
    #endif

    static func markdown(_ paper: Paper) throws -> String {
        try RelayMarkSourceCodec.projectDocumentMarkdown(paper.editor.document.authoredDocument())
    }
}
