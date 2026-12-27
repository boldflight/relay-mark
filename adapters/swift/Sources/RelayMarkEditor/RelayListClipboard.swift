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
        var lists: [ObjectIdentifier: NSTextList] = [:]
        result.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            guard let style = value as? NSParagraphStyle, style.textLists.contains(where: { shown($0) != nil }),
                  let copy = style.mutableCopy() as? NSMutableParagraphStyle else { return }
            copy.textLists = style.textLists.map { list in
                guard let marker = shown(list) else { return list }
                if let known = lists[ObjectIdentifier(list)] { return known }
                let written = NSTextList(markerFormat: marker, options: 0)
                lists[ObjectIdentifier(list)] = written
                return written
            }
            result.addAttribute(.paragraphStyle, value: copy, range: range)
            changed = true
        }
        return changed ? result : nil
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
        var html = "", open: [Kind] = [], hasLists = false, at = 0
        func close() { html += "</li></" + (open.removeLast().isNumber ? "ol>" : "ul>") }
        while at < plain.length {
            var end = 0, contentsEnd = 0
            plain.getParagraphStart(nil, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: at, length: 0))
            let lists = (rich.attribute(.paragraphStyle, at: at, effectiveRange: nil) as? NSParagraphStyle)?.textLists ?? []
            while open.count > lists.count { close() }
            if let list = lists.last {
                hasLists = true
                let kind = Kind(list)
                if open.count == lists.count {
                    if open.last == kind { html += "</li>" } else { close() }
                }
                if open.count < lists.count {
                    let start = kind.isNumber && list.startingItemNumber != 1 ? " start=\"\(list.startingItemNumber)\"" : ""
                    html += kind.isNumber ? "<ol\(start)>" : kind == .task ? "<ul data-relay-task-list=\"true\">" : "<ul>"
                    open.append(kind)
                }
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
