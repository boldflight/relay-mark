import Foundation
@testable import RelayMarkEditor
@testable import RelayMarkEditorCore
import Testing
import RelayMarkCollaboration
import RelayMarkNativeCollaboration
import RelayMarkSwift
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Collapsible headings, as the web's paper headings fold: by the section's
/// destination name, local to the open paper, hiding without changing the text.
@MainActor @Suite(.serialized)
struct RelayMarkEditorSectionFoldingTests {
    private let markdown = "# One\n\nFirst para\n\nSecond para\n\n## Sub\n\nThird para\n\n# Two\n\nFourth para"

    private func document(_ markdown: String) throws -> RelayMarkNativeDocument {
        let document = RelayMarkNativeDocument()
        _ = try document.initializeDocument(authoredAST: RelayMarkSourceCodec.parseDocument(markdown, namespace: "folding"))
        return document
    }

    private func mount(_ editor: RelayMarkEditorSession) -> (RelayMarkEditorView.TextCoordinator, CollaborationTextView) {
        let coordinator = RelayMarkEditorView.TextCoordinator(session: editor)
        let view = coordinator.makeTextView(accessibilityLabel: "Paper")
        #if os(macOS)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 800))
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 800)
        scroll.documentView = view
        #else
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        view.layoutIfNeeded()
        #endif
        return (coordinator, view)
    }

    /// The paper offsets where TextKit laid out a paragraph.
    private func laidOutStarts(_ view: CollaborationTextView) throws -> Set<Int> {
        let manager = try #require(view.textLayoutManager)
        let geometry = try #require(RelayTextKitRanges(manager))
        var starts = Set<Int>()
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            starts.insert(geometry.offset(fragment.rangeInElement.location)); return true
        }
        return starts
    }

    private func offset(of text: String, in view: CollaborationTextView) -> Int {
        #if os(macOS)
        (view.string as NSString).range(of: text).location
        #else
        (view.text as NSString).range(of: text).location
        #endif
    }

    private func select(_ location: Int, in view: CollaborationTextView, _ coordinator: RelayMarkEditorView.TextCoordinator) {
        #if os(macOS)
        view.setSelectedRange(NSRange(location: location, length: 0))
        #else
        view.selectedRanges = [NSRange(location: location, length: 0)]
        coordinator.textViewDidChangeSelection(view)
        #endif
    }

    @Test func hostSelectionMenuUsesOnlyTheCurrentPaperRange() throws {
        let editor = try RelayMarkEditorSession(document: try document("A phrase"), persist: { _ in })
        let (coordinator, view) = mount(editor)
        let range = NSRange(location: 2, length: 6)
        var services = RelayMarkEditorServices()
        var invoked: NSRange?
        services.selectionMenu = { selection in
            guard selection == range else { return [] }
            return [RelayMarkSelectionAction(name: "Lookup") { invoked = $0; return true }]
        }
        #if os(macOS)
        view.setSelectedRange(range)
        #else
        view.selectedRanges = [range]
        coordinator.textViewDidChangeSelection(view)
        #endif
        let action = try #require(view.menuEntries(services: services).first { $0.title == "Lookup" })
        action.run()
        #expect(invoked == range)
        select(2, in: view, coordinator)
        #expect(view.menuEntries(services: services).isEmpty)
    }

    /// The same names the web gives these headings (checked against
    /// paperDocumentDestinations): derived from the text and made unique.
    @Test func sectionsAreNamedAsOnTheWeb() throws {
        let editor = try RelayMarkEditorSession(document: try document(
            "# Hello World\n\n## Hello World\n\n# Ça va?\n\n# ℌey!\n\n# 日本語\n\n#   A -- b  "), persist: { _ in })
        #expect(editor.sections.map(\.id) == ["hello-world", "hello-world-2", "ca-va", "ey", "section", "a----b"])
    }

    /// A section runs to the next heading of the same or a higher level.
    @Test func foldingHidesTheSectionsParagraphsAndOnlyThose() throws {
        let editor = try RelayMarkEditorSession(document: try document(markdown), persist: { _ in })
        let (coordinator, view) = mount(editor)
        defer { coordinator.retire(view) }
        #expect(editor.sections.map(\.id) == ["one", "sub", "two"])
        let before = String(editor.text.characters)
        #expect(view.toggleSection("one"))
        let shown = try laidOutStarts(view)
        for hidden in ["First para", "Second para", "Sub", "Third para"] {
            #expect(!shown.contains(offset(of: hidden, in: view)), "\(hidden) is still laid out")
        }
        for visible in ["One", "Two", "Fourth para"] {
            #expect(shown.contains(offset(of: visible, in: view)), "\(visible) is hidden")
        }
        #expect(String(editor.text.characters) == before)
        #expect(view.textLayoutManager != nil)
        #expect(view.toggleSection("one"))
        #expect(try laidOutStarts(view).contains(offset(of: "Second para", in: view)))
    }

    @Test func movingTheCaretIntoAFoldedSectionUnfoldsIt() throws {
        let editor = try RelayMarkEditorSession(document: try document(markdown), persist: { _ in })
        let (coordinator, view) = mount(editor)
        defer { coordinator.retire(view) }
        #expect(view.toggleSection("sub"))
        #expect(!(try laidOutStarts(view)).contains(offset(of: "Third para", in: view)))
        select(offset(of: "Third para", in: view) + 2, in: view, coordinator)
        #expect(editor.foldedSections.isEmpty)
        #expect(try laidOutStarts(view).contains(offset(of: "Third para", in: view)))
    }

    /// A peer's edit inside a folded section changes the text but not the fold.
    @Test func aPeersEditInsideAFoldedSectionStaysHidden() throws {
        let document = try document(markdown)
        let remote = RelayMarkNativeDocument()
        try remote.applyUpdate(document.encodeUpdate())
        let editor = try RelayMarkEditorSession(document: document, persist: { _ in })
        let (coordinator, view) = mount(editor)
        defer { coordinator.retire(view) }
        #expect(view.toggleSection("one"))
        let path = try #require(try remote.richProseProjection().textPosition(
            replacing: NSRange(location: offset(of: "Second para", in: view), length: 0))).path
        let update = try RelayMarkNativeRichTextMutation.replace(document: remote, path: path,
            start: 0, end: 0, text: "Peer ", attributes: [:])
        try editor.applyRemoteUpdate(update)
        coordinator.update(view)
        #expect(String(editor.text.characters).contains("Peer Second para"))
        #expect(editor.foldedSections == ["one"])
        let shown = try laidOutStarts(view)
        #expect(!shown.contains(offset(of: "Peer Second para", in: view)))
        #expect(shown.contains(offset(of: "Fourth para", in: view)))
        #expect(view.textLayoutManager != nil)
    }

    /// VoiceOver folds and unfolds the section whose heading holds the caret,
    /// and the action's name says which it will do.
    @Test func voiceOverFoldsTheSectionAtTheCaret() throws {
        let editor = try RelayMarkEditorSession(document: try document(markdown), persist: { _ in })
        let (coordinator, view) = mount(editor)
        defer { coordinator.retire(view) }
        select(1, in: view, coordinator)
        func actions() -> [(String, () -> Bool)] {
            #if os(macOS)
            (view.accessibilityCustomActions() ?? []).map { action in (action.name, { action.handler?() ?? false }) }
            #else
            (view.accessibilityCustomActions ?? []).map { action in (action.name, { action.actionHandler?(action) ?? false }) }
            #endif
        }
        let collapse = try #require(actions().first { $0.0 == "Collapse section" })
        #expect(collapse.1())
        #expect(editor.foldedSections == ["one"])
        let expand = try #require(actions().first { $0.0 == "Expand section" })
        #expect(expand.1())
        #expect(editor.foldedSections.isEmpty)
    }

    #if os(macOS)
    /// In a window, as the app hosts it, the paper settles in one layout: its
    /// container is the width its margins leave, and no layout is left pending.
    /// A container that disagrees with the view's width tracking makes AppKit
    /// re-lay it out until it gives up ("failed to converge").
    @Test func thePaperSettlesInOneLayout() throws {
        let editor = try RelayMarkEditorSession(document: try document(markdown), persist: { _ in })
        let coordinator = RelayMarkEditorView.TextCoordinator(session: editor)
        let view = coordinator.makeTextView(accessibilityLabel: "Paper")
        defer { coordinator.retire(view) }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scroll.documentView = view
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = scroll
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        window.layoutIfNeeded()
        let container = try #require(view.textContainer)
        #expect(!view.needsLayout)
        #expect(abs(container.size.width - (600 - RelayPaperMargins.leading - RelayPaperMargins.trailing)) < 0.5)
        // Setting the width the view already tracks changes nothing.
        let before = container.size
        container.size = before
        #expect(container.size == before)
    }
    #endif

}
