import Foundation
import RelayMarkEditorCore
import RelayMarkProseProjection
#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers
#endif

/// Lists on the clipboard. Rich text carries a checklist item with the system's own box or
/// check marker, which other apps show, and rich text with lists comes back as lists.
@MainActor
enum RelayListClipboard {
    /// Only the system's named markers survive its rich text reader; a literal ☐ comes back as nothing.
    private static func shown(_ list: NSTextList) -> NSTextList.MarkerFormat? {
        switch list.markerFormat {
        case .tickedItem: .check
        case .untickedItem: .box
        default: nil
        }
    }

    /// The selected text as other apps take it: tables as rows, checklist items with their
    /// checkboxes. Nil when it holds neither and the text view's own copy is right.
    static func leaving(_ text: NSAttributedString, _ ranges: [NSRange], tables: RelayTableSpans = RelayTableSpans()) -> NSAttributedString? {
        guard !ranges.contains(where: { NSMaxRange($0) > text.length }) else { return nil }
        let result = NSMutableAttributedString(), plain = text.string as NSString
        var changed = false
        for (index, range) in ranges.enumerated() {
            // As the text view joins them: parts of one line together, other lines apart.
            if index > 0, NSMaxRange(plain.paragraphRange(for: ranges[index - 1])) <= range.location { result.append(NSAttributedString(string: "\n")) }
            let table = tables.readable(text, range: range)
            changed = changed || table != nil
            result.append(table ?? text.attributedSubstring(from: range))
        }
        return writeLists(in: result) || changed ? result : nil
    }

    /// Gives checklist items the system's markers; false when there are none. Rich text keeps one
    /// marker for each level of an outermost list, so an item whose lists differ from those
    /// before it starts lists of its own, and a numbered list among them goes on at its next number.
    private static func writeLists(in result: NSMutableAttributedString) -> Bool {
        func lists(at place: Int) -> [NSTextList] {
            (result.attribute(.paragraphStyle, at: place, effectiveRange: nil) as? NSParagraphStyle)?.textLists ?? []
        }
        let plain = result.string as NSString
        var found = false
        result.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: plain.length)) { value, _, stop in
            found = (value as? NSParagraphStyle)?.textLists.contains { shown($0) != nil } == true
            if found { stop.pointee = true }
        }
        guard found else { return false }
        var levels: [(source: NSTextList, written: NSTextList)] = [], counts: [ObjectIdentifier: Int] = [:], at = 0
        while at < plain.length {
            let range = plain.paragraphRange(for: NSRange(location: at, length: 0)), source = lists(at: at)
            at = NSMaxRange(range)
            guard let last = source.last else { levels = []; continue }
            if zip(levels, source).contains(where: { $0.source !== $1 }) { levels = [] }
            for list in source.dropFirst(levels.count) {
                let written = NSTextList(markerFormat: shown(list) ?? list.markerFormat, options: Int(list.listOptions.rawValue))
                written.startingItemNumber = list.startingItemNumber + counts[ObjectIdentifier(list), default: 0]
                levels.append((list, written))
            }
            counts[ObjectIdentifier(last), default: 0] += 1
            guard let style = result.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
                  let copy = style.mutableCopy() as? NSMutableParagraphStyle else { continue }
            copy.textLists = levels.prefix(source.count).map(\.written)
            result.addAttribute(.paragraphStyle, value: copy, range: range)
        }
        return true
    }

    #if !os(macOS)
    static func write(_ visible: NSAttributedString, to pasteboard: UIPasteboard) {
        var item: [String: Any] = [UTType.utf8PlainText.identifier: visible.string]
        for (type, format) in [(UTType.rtf, NSAttributedString.DocumentType.rtf), (.flatRTFD, .rtfd)] {
            item[type.identifier] = try? visible.data(from: NSRange(location: 0, length: visible.length), documentAttributes: [.documentType: format])
        }
        pasteboard.items = [item]
    }
    #endif

    private enum Kind: Equatable {
        case task, bullet, number(ObjectIdentifier)
        var isNumber: Bool { if case .number = self { true } else { false } }
        init(_ list: NSTextList) {
            let format = list.markerFormat.rawValue
            if [.box, .check].contains(list.markerFormat) { self = .task
            } else if ["decimal", "alpha", "latin", "roman", "hexadecimal", "octal"].contains(where: format.contains) { self = .number(ObjectIdentifier(list))
            } else { self = .bullet }
        }
    }

    /// Several paragraphs with lists as the HTML a paste understands, or nil: part of one
    /// line pastes into the line it lands in. Only text, marks and links are taken.
    static func html(_ rich: NSAttributedString) -> String? {
        let plain = rich.string as NSString
        guard plain.contains("\n"), !plain.contains("\u{FFFC}") else { return nil }
        var html = "", open: [(kind: Kind, depth: Int, next: Int)] = [], hasLists = false, at = 0
        func close() { html += "</li></" + (open.removeLast().kind.isNumber ? "ol>" : "ul>") }
        while at < plain.length {
            var end = 0, contentsEnd = 0
            plain.getParagraphStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: at, length: 0))
            let lists = (rich.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)?.textLists ?? []
            let deepest = open.count
            while let last = open.last, last.depth > lists.count { close() }
            if let list = lists.last {
                hasLists = true
                let kind = Kind(list)
                if let last = open.last, last.depth == lists.count {
                    // After a nested list, rich text can go on with the same numbers as another list.
                    let goesOn = open.count < deepest && kind.isNumber && last.kind.isNumber && list.startingItemNumber == last.next
                    if last.kind == kind || goesOn { html += "</li>"; open[open.count - 1].kind = kind } else { close() }
                }
                // A copy can start inside a nested list, so its first level need not be the outermost.
                if open.last?.depth != lists.count {
                    let start = kind.isNumber && list.startingItemNumber != 1 ? " start=\"\(list.startingItemNumber)\"" : ""
                    html += kind.isNumber ? "<ol\(start)>" : kind == .task ? "<ul data-relay-task-list=\"true\">" : "<ul>"
                    open.append((kind, lists.count, list.startingItemNumber))
                }
                open[open.count - 1].next += 1
                html += kind == .task ? "<li data-checked=\"\(list.markerFormat == .check)\">" : "<li>"
            }
            html += "<p>" + inline(rich.attributedSubstring(from: NSRange(location: at, length: contentsEnd - at))) + "</p>"
            at = end
        }
        while !open.isEmpty { close() }
        return hasLists ? html : nil
    }

    private static func inline(_ line: NSAttributedString) -> String {
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        let value = NativeProseCodec.value(line)
        var html = ""
        for run in value.runs {
            let intent = run.inlinePresentationIntent ?? [], offered = run[RelayMarkOfferedMarksAttribute.self] ?? []
            var text = escaped(String(value[run.range].characters))
            if intent.contains(.code) { text = "<code>\(text)</code>" }
            if intent.contains(.strikethrough) { text = "<s>\(text)</s>" }
            if intent.contains(.emphasized) { text = "<em>\(text)</em>" }
            if intent.contains(.stronglyEmphasized) { text = "<strong>\(text)</strong>" }
            if offered.contains(.underline) { text = "<u>\(text)</u>" }
            if let link = run.link { text = "<a href=\"\(escaped(link.absoluteString))\">\(text)</a>" }
            html += text
        }
        return html
    }
}
