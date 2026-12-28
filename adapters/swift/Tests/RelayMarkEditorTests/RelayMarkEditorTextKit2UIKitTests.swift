import Foundation
@testable import RelayMarkEditor
@testable import RelayMarkEditorCore
import Testing
import RelayMarkCollaboration
import RelayMarkNativeCollaboration
import RelayMarkSwift
#if os(iOS)
import UIKit
import UniformTypeIdentifiers

/// The paper stays on TextKit 2; each table has an isolated native TextKit 1 view.
@MainActor @Suite(.serialized)
struct RelayMarkEditorTextKit2UIKitTests {
    private let markdown = """
    Before

    | Name | Note |
    | --- | --- |
    | left cell | right cell |
    | lower left | lower right |

    After
    """

    private func mount() throws -> (RelayMarkEditorSession,
        RelayMarkEditorView.TextCoordinator, CollaborationTextView, UIWindow) {
        let document = RelayMarkNativeDocument()
        _ = try document.initializeDocument(authoredAST: RelayMarkSourceCodec.parseDocument(markdown, namespace: "uikit"))
        let editor = try RelayMarkEditorSession(document: document, persist: { _ in })
        let coordinator = RelayMarkEditorView.TextCoordinator(session: editor)
        let view = coordinator.makeTextView(accessibilityLabel: "Paper")
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        let window = UIWindow(frame: view.frame)
        let controller = UIViewController()
        window.rootViewController = controller
        controller.view.addSubview(view)
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        view.layoutIfNeeded()
        let manager = try #require(view.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        manager.textViewportLayoutController.layoutViewport()
        view.layoutIfNeeded()
        return (editor, coordinator, view, window)
    }

    private func retire(_ coordinator: RelayMarkEditorView.TextCoordinator,
                        _ view: CollaborationTextView, _ window: UIWindow) {
        window.endEditing(true)
        coordinator.retire(view)
        window.isHidden = true
        window.rootViewController = nil
    }

    @Test func nativeTableEditorsDoNotDowngradeThePaper() throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        #expect(view.textLayoutManager != nil)
        #expect(view.text == "Before\n\u{FFFC}\nAfter")
        let table = try #require(view.paper.tables.spans.first?.table)
        #expect(table.cells.map(\.text.string) == ["Name", "Note", "left cell", "right cell", "lower left", "lower right"])
        #expect(table.grid.layout(width: 390).height > 0)
        #expect(table.grid.textView.textLayoutManager == nil)
        #expect(view.textLayoutManager != nil)
        let search = try #require(view.findInteraction?.delegate as? RelayPaperTextSearch)
        let match = (String(editor.text.characters) as NSString).range(of: "lower right")
        search.decorate(foundTextRange: RelayPaperTextRange(match), document: nil, usingStyle: .highlighted)
        #expect(search.decorations[match] == .highlighted)
        #expect(table.readable.string == "Name\tNote\nleft cell\tright cell\nlower left\tlower right")
        let ignored = coordinator.textView(view, writingToolsIgnoredRangesInEnclosingRange:
            NSRange(location: 0, length: (view.text as NSString).length)).map(\.rangeValue)
        #expect(ignored == [NSRange(location: 7, length: 1)])
    }

    /// The paper's view holds the table as one character: focus left there, a key replaces the table.
    @Test(arguments: [false, true])
    func aRevealedCellAnchorSelectsOnlyItsWords(keyboardUp: Bool) throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        let source = RelayMarkAnchor.Source.document(id: "note", incarnation: "one", schema: "relaymark-prosemirror", root: "default")
        let words = (String(editor.text.characters) as NSString).range(of: "right cell")
        editor.setNativeSelection(words)
        let anchor = try editor.captureAnchor(source: source)
        editor.setNativeSelection(NSRange(location: 0, length: 0))
        coordinator.update(view)
        if keyboardUp { try #require(view.becomeFirstResponder()) }

        #expect(try editor.revealAnchor(anchor, source: source).state == .attached)

        let table = try #require(view.paper.tables.spans.first?.table), native = table.grid.textView
        #expect((native.text as NSString).substring(with: native.selectedRange) == "right cell")
        #expect(editor.nativeSelection == words)
        #expect(!view.isFirstResponder, "The paper's view would replace the whole table")
        #expect(native.isFirstResponder == keyboardUp, "Showing a mark never brings up the keyboard")
        guard keyboardUp else { return }
        native.insertText("new")
        coordinator.update(view)
        #expect(table.cells.map(\.text.string) == ["Name", "Note", "left cell", "new", "lower left", "lower right"])
    }

    /// A command, an undo or a host places the selection in a cell while the paper's own view has the keyboard.
    @Test func aSelectionPlacedInACellTakesTheKeyboardThere() throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        try #require(view.becomeFirstResponder())
        editor.setNativeSelection((String(editor.text.characters) as NSString).range(of: "right cell"))
        coordinator.update(view)
        let table = try #require(view.paper.tables.spans.first?.table)
        #expect(view.selectedRange.length == 0, "The paper's view selected the whole table")
        #expect(!view.isFirstResponder && table.grid.textView.isFirstResponder)
        table.grid.textView.insertText("new")
        coordinator.update(view)
        // Keys that still reach the paper's view change nothing.
        view.insertText("AFTER")
        #expect(table.cells.map(\.text.string) == ["Name", "Note", "left cell", "new", "lower left", "lower right"])
    }

    @Test(arguments: [false, true]) func aTableInsertedFromThePaperTakesTypingInItsFirstCell(inEmptyParagraph: Bool) throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        try #require(view.becomeFirstResponder())
        view.selectedRange = (view.text as NSString).range(of: "After")
        if inEmptyParagraph { view.deleteBackward() }
        editor.insertTable()
        try #require(editor.failure == nil)
        coordinator.update(view)
        // The window's next layout pass, in which TextKit adds the new table's view, and the turn that ends it.
        window.layoutIfNeeded()
        RunLoop.main.run(mode: .default, before: .now)
        let table = try #require(view.paper.tables.spans.last?.table)
        let focused = try #require(firstResponder(in: window), "No text view has the keyboard")
        try #require(focused === table.grid.textView, "The keyboard is not in the new table")
        // As the system can, this inserts without asking the delegate first.
        focused.insertText("typed")
        #expect(table.grid.nativeSelection == NSRange(location: 5, length: 0))
        coordinator.update(view)
        #expect(view.paper.tables.spans.count == 2 && table.cells.count == 9, "Typing replaced the new table")
        #expect(table.cells.map(\.text.string) == ["typed"] + Array(repeating: "", count: 8))
        #expect(focused.isFirstResponder && focused.text.hasPrefix("typed\n"))
    }

    private func firstResponder(in view: UIView) -> UITextView? {
        if view.isFirstResponder { return view as? UITextView }
        return view.subviews.lazy.compactMap { firstResponder(in: $0) }.first
    }

    @Test(arguments: [0, 1]) func anUpdateLeavesTheCaretBesideATable(after: Int) throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        try #require(view.becomeFirstResponder())
        let span = try #require(view.paper.tables.spans.first)
        let caret = NSRange(location: span.view + after, length: 0)
        view.selectedRange = caret
        coordinator.update(view)
        #expect(view.selectedRange == caret && view.isFirstResponder)
        view.insertText("AFTER")
        #expect(span.table.cells.count == 6 && !String(editor.text.characters).contains("AFTER"))
    }

    @Test func aRevealedAnchorInTheTextTakesNoKeyboard() throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        let source = RelayMarkAnchor.Source.document(id: "note", incarnation: "one", schema: "relaymark-prosemirror", root: "default")
        editor.setNativeSelection((String(editor.text.characters) as NSString).range(of: "After"))
        let anchor = try editor.captureAnchor(source: source)
        editor.setNativeSelection(NSRange(location: 0, length: 0))
        #expect(try editor.revealAnchor(anchor, source: source).state == .attached)
        #expect((view.text as NSString).substring(with: view.selectedRange) == "After" && !view.isFirstResponder)
    }

    @Test func nativeTableTypingAndUndoUseTheSharedSession() throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        let table = try #require(view.paper.tables.spans.first?.table)
        table.grid.layout(width: 390)
        let native = table.grid.textView
        try #require(native.window === window)
        try #require(native.isEditable)
        try #require(table.editing?.isEditable == true)
        try #require(table.grid.projection.supportsEditing)
        try #require(native.becomeFirstResponder())
        let before = String(editor.text.characters)
        let start = (before as NSString).range(of: "right cell").location + 5
        native.selectedRange = try #require(table.grid.projection.nativeRange(forPaper: NSRange(location: start, length: 0)))
        native.insertText(" edited")
        coordinator.update(view)
        #expect(editor.failure == nil)
        #expect(String(editor.text.characters).contains("right edited cell"))
        #expect(native.text.contains("right edited cell"))
        #expect(view.textLayoutManager != nil && native.textLayoutManager == nil)
        try #require(native.undoManager).undo()
        coordinator.update(view)
        #expect(String(editor.text.characters) == before)
        #expect(native.text.contains("right cell") && !native.text.contains("edited"))
    }

    @Test(arguments: ["replace", "delete", "return"])
    func nativeTableInputOperationsPreserveCellsAndSharedUndo(operation: String) throws {
        let (editor, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        let table = try #require(view.paper.tables.spans.first?.table)
        table.grid.layout(width: 390)
        let native = table.grid.textView
        try #require(native.window === window && native.isEditable)
        try #require(native.becomeFirstResponder())
        let before = String(editor.text.characters)
        let cell = (before as NSString).range(of: "right cell")
        let selected = operation == "replace"
            ? NSRange(location: cell.location, length: 5)
            : NSRange(location: cell.location + 5, length: 0)
        native.selectedRange = try #require(table.grid.projection.nativeRange(forPaper: selected))
        let expected: String
        switch operation {
        case "replace":
            native.insertText("new")
            expected = (before as NSString).replacingCharacters(in: selected, with: "new")
        case "delete":
            native.deleteBackward()
            expected = (before as NSString).replacingCharacters(in: NSRange(location: selected.location - 1, length: 1), with: "")
        default:
            native.insertText("\n")
            expected = (before as NSString).replacingCharacters(in: selected, with: "\n")
        }
        coordinator.update(view)
        #expect(editor.failure == nil)
        #expect(String(editor.text.characters) == expected)
        #expect(table.cells.count == 6)
        #expect(view.textLayoutManager != nil && native.textLayoutManager == nil)
        try #require(native.undoManager).undo()
        coordinator.update(view)
        #expect(String(editor.text.characters) == before)
        #expect(table.cells.count == 6)
        #expect(native.text.contains("right cell"))
    }

    /// The task-checkbox tap must not win over UITextView's own taps, or a tap
    /// in the paper never places the caret and the keyboard never appears.
    @Test func taskTapLeavesTheTextViewsOwnTapsWorking() throws {
        let (_, coordinator, view, window) = try mount()
        defer { retire(coordinator, view, window) }
        let recognizers = view.gestureRecognizers ?? []
        let task = try #require(recognizers.first { $0.name == RelayMarkEditorView.taskTapName })
        let others = recognizers.filter { $0 !== task }
        #expect(!others.isEmpty)
        for other in others {
            #expect(task.delegate?.gestureRecognizer?(task, shouldRecognizeSimultaneouslyWith: other) == true)
        }
    }

}
#endif
