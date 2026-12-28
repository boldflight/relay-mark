import Foundation
import Testing
import RelayMarkCollaboration
@testable import RelayMarkEditorCore
import RelayMarkNativeCollaboration
import RelayMarkSwift

/// Marks and comments made and shown in the open paper, over live edits from another person.
@MainActor @Suite("Editor anchors")
struct RelayMarkEditorAnchorTests {
    private struct Fixture: Decodable {
        struct Case: Decodable { let name: String, updates: [Data], expected: RelayMarkAnchor.Resolution }
        let source: RelayMarkAnchor.Source, seed: Data, anchor: RelayMarkAnchor, cases: [Case]
    }
    @MainActor private struct Paper {
        let document: RelayMarkNativeDocument, peer: RelayMarkNativeDocument, editor: RelayMarkEditorSession
        var text: NSString { String(editor.text.characters) as NSString }
        func select(_ words: String) { editor.setNativeSelection(text.range(of: words)) }
        var selected: String? { editor.nativeSelection.map { text.substring(with: $0) } }
    }
    private let source = RelayMarkAnchor.Source.document(id: "note-1", incarnation: "one", schema: "relaymark-prosemirror", root: "default")

    private func paper(_ markdown: String, canEdit: Bool = true) throws -> Paper {
        let document = RelayMarkNativeDocument(), peer = RelayMarkNativeDocument()
        try peer.applyUpdate(document.initializeDocument(authoredAST: RelayMarkSourceCodec.parseDocument(markdown, namespace: "editor-anchors")))
        return Paper(document: document, peer: peer, editor: try RelayMarkEditorSession(document: document, canEdit: { canEdit }, persist: { _ in }))
    }

    private func text(of anchor: RelayMarkAnchor) throws -> (start: RelayMarkAnchor.Point, end: RelayMarkAnchor.Point, quote: RelayMarkAnchor.Quote, range: RelayMarkRelativeRange) {
        guard case let .text(start, end, quote, range?) = anchor.target else { throw RelayMarkEditorSession.AnchorFailure.unavailable }
        return (start, end, quote, range)
    }

    /// Fails when either end takes the default association: the typed words join the mark, and it reads as changed.
    @Test("Words typed by another person at either edge stay outside the mark")
    func edges() throws {
        let paper = try paper("Please call Jane today.")
        paper.select("Jane")
        let anchor = try paper.editor.captureAnchor(source: source)
        let target = try text(of: anchor)
        #expect(anchor.source == source && target.quote == .init(exact: "Jane", prefix: "Please call ", suffix: " today."))
        #expect(target.start.offset == 12 && target.end.offset == 16 && target.range.version == 1)
        #expect(try paper.document.resolve(anchor: target.range.anchor)?.association == 0)
        #expect(try paper.document.resolve(anchor: target.range.head)?.association == -1)

        try paper.editor.applyRemoteUpdate(paper.peer.insertText(" Doe", at: 16, path: [0, 0]))
        try paper.editor.applyRemoteUpdate(paper.peer.insertText("Dr ", at: 12, path: [0, 0]))
        paper.editor.setNativeSelection(NSRange(location: 0, length: 0))
        #expect(try paper.editor.revealAnchor(anchor, source: source).state == .attached)
        #expect(paper.selected == "Jane" && paper.editor.nativeSelection?.location == 15)
        #expect(paper.editor.focusRequest == .reveal, "Showing a mark is reading, not writing")
    }

    @Test("A mark made in the browser is shown only where the shared cases attach it")
    func browserCases() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appendingPathComponent("spec/relaymark/annotations/anchors-yjs-v1.json")))
        for item in fixture.cases {
            let document = RelayMarkNativeDocument()
            for update in [fixture.seed] + item.updates { try document.applyUpdate(update) }
            let editor = try RelayMarkEditorSession(document: document, persist: { _ in })
            let before = NSRange(location: 1, length: 0)
            editor.setNativeSelection(before)
            #expect(try editor.revealAnchor(fixture.anchor, source: fixture.source) == item.expected, "\(item.name)")
            let selection = try #require(editor.nativeSelection)
            if item.expected.state == .attached {
                #expect((String(editor.text.characters) as NSString).substring(with: selection) == "Jane", "\(item.name)")
            } else {
                #expect(selection == before && editor.focusRequest == nil, "\(item.name)")
            }
        }
    }

    @Test("An anchor from another replica is detached and moves nothing, though its words are here")
    func otherReplica() throws {
        let paper = try paper("Please call Jane today.")
        paper.select("Jane")
        let anchor = try paper.editor.captureAnchor(source: source)
        paper.select("Please")
        let later = RelayMarkAnchor.Source.document(id: "note-1", incarnation: "two", schema: "relaymark-prosemirror", root: "default")
        let resolution = try paper.editor.revealAnchor(anchor, source: later)
        #expect(resolution.state == .detached && resolution.reason == .sourceChanged)
        #expect(paper.selected == "Please" && paper.editor.focusRequest == nil)
        #expect(throws: RelayMarkEditorSession.AnchorFailure.unavailable) {
            try paper.editor.captureAnchor(source: .edition(id: "note-1", revision: "1"))
        }
    }

    @Test("A selection over blocks keeps only the words, in UTF-16 units")
    func severalBlocks() throws {
        let paper = try paper("One 👩🏽‍🚀 two\n\nThree four")
        // From the end of the first block's emoji through the break into the second block.
        let start = paper.text.range(of: "two").location, end = NSMaxRange(paper.text.range(of: "Three"))
        paper.editor.setNativeSelection(NSRange(location: start, length: end - start))
        let anchor = try paper.editor.captureAnchor(source: source), target = try text(of: anchor)
        #expect(target.quote.exact == "two\nThree")
        #expect(target.start.offset == "One 👩🏽‍🚀 ".utf16.count && target.end.offset == 5 && target.start.blockID != target.end.blockID)
        #expect(try paper.document.anchorPoint(target.range.anchor) == target.start)
        #expect(try paper.document.anchorPoint(target.range.head) == target.end)

        // Only the break before the second block's words: the empty end is not marked.
        paper.editor.setNativeSelection(NSRange(location: start + 3, length: end - start - 3))
        let second = try text(of: paper.editor.captureAnchor(source: source))
        #expect(second.quote.exact == "Three" && second.start == .init(blockID: target.end.blockID, offset: 0))
        #expect(try paper.document.anchorPoint(second.range.anchor) == second.start)
    }

    @Test("A mark that starts and ends on a reference holds to the reference")
    func references() throws {
        let paper = try paper("Ask today")
        paper.editor.setNativeSelection(NSRange(location: 4, length: 0))
        let insertion = try paper.editor.prepareReferenceInsertion(.tag)
        paper.editor.insertTag(id: "11111111-2222-4333-8444-555555555555", name: "care", using: insertion)
        #expect(paper.editor.failure == nil)
        let tag = paper.text.range(of: "\u{FFFC}")
        paper.editor.setNativeSelection(tag)
        let anchor = try paper.editor.captureAnchor(source: source), target = try text(of: anchor)
        #expect(target.quote.exact == "\u{FFFC}" && target.start.offset == 4 && target.end.offset == 5)
        #expect(try paper.document.anchorPoint(target.range.anchor) == target.start)
        #expect(try paper.document.anchorPoint(target.range.head) == target.end)
        paper.editor.setNativeSelection(NSRange(location: 0, length: 0))
        #expect(try paper.editor.revealAnchor(anchor, source: source).state == .attached)
        #expect(paper.editor.nativeSelection == tag)
    }

    @Test("A reader who cannot edit can mark, and a caret marks nothing")
    func readers() throws {
        let paper = try paper("Please call Jane today.", canEdit: false)
        paper.select("Jane")
        #expect(try text(of: paper.editor.captureAnchor(source: source)).quote.exact == "Jane")
        paper.editor.setNativeSelection(NSRange(location: 3, length: 0))
        #expect(throws: RelayMarkEditorSession.AnchorFailure.nothingSelected) { try paper.editor.captureAnchor(source: source) }
    }

    @Test("Input that is not shared yet makes no anchor")
    func unshared() throws {
        enum Failed: Error { case disk }
        let document = RelayMarkNativeDocument()
        _ = try document.initializeDocument(authoredAST: RelayMarkSourceCodec.parseDocument("Please call Jane", namespace: "editor-anchors"))
        var fails = true
        let editor = try RelayMarkEditorSession(document: document, persist: { _ in if fails { throw Failed.disk } })
        editor.edit(AttributedString("Please call Jane now"))
        editor.setNativeSelection(NSRange(location: 17, length: 3))
        #expect(editor.hasUnpersistedTransaction)
        #expect(throws: RelayMarkEditorSession.AnchorFailure.unavailable) { try editor.captureAnchor(source: source) }
        fails = false
        editor.retryPersistence()
        editor.setNativeSelection(NSRange(location: 17, length: 3))
        #expect(try text(of: editor.captureAnchor(source: source)).quote.exact == "now")
    }

    @Test("A mark on a whole list item selects the item, inside a folded section too")
    func wholeBlock() throws {
        let paper = try paper("# Plan\n\n- Call Jane\n- Bring maps\n\n# Later")
        let place = paper.text.range(of: "Bring maps")
        let item = try #require(try paper.document.identifiedBlockPaths().first { $0.path == [1, 1] })
        #expect(paper.editor.toggleSection(try #require(paper.editor.sections.first?.id)))
        let anchor = RelayMarkAnchor(source: source, target: .block(id: item.id))
        #expect(try paper.editor.revealAnchor(anchor, source: source).state == .attached)
        #expect(paper.editor.nativeSelection == place && paper.editor.foldedSections.isEmpty)
    }
}
