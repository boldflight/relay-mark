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

    static func markdown(_ paper: Paper) throws -> String {
        try RelayMarkSourceCodec.projectDocumentMarkdown(paper.editor.document.authoredDocument())
    }
}
