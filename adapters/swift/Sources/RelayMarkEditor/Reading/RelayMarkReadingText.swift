import Foundation
import RelayMarkCollaboration
import RelayMarkEditorCore
import RelayMarkProseProjection
import RelayMarkSwift
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The platform-neutral half of a reading view: the shown text, and the
/// mapping between passages, offsets and TextKit's own geometry.
@MainActor
final class RelayMarkReadingText {
    private(set) var document: RelayMarkReadingDocument?
    private(set) var style: RelayMarkReadingStyle?
    /// The document's reading stops with the view ranges that show them. A table is one stop.
    private(set) var stops: [(unit: RelayMarkReadingUnit, ranges: [NSRange])] = []
    private(set) var imageRevision = 0
    private var tables = RelayTableSpans()
    /// Paragraphs TextKit skips: authored anchors show nothing to a reader.
    private var hidden: Set<Int> = []
    private var passages: [(passage: RelayMarkReadingDocument.Passage, ranges: [NSRange])] = []

    func needsRender(_ document: RelayMarkReadingDocument, _ style: RelayMarkReadingStyle, imageRevision: Int) -> Bool {
        self.style != style || self.imageRevision != imageRevision || self.document != document
    }

    func render(_ document: RelayMarkReadingDocument, _ style: RelayMarkReadingStyle, images: RelayMarkImageStore?,
                link: @escaping (String) -> Void) -> NSAttributedString {
        self.document = document; self.style = style; imageRevision = images?.revision ?? 0
        let prose = document.prose
        let rendered = NativeProseCodec.viewText(prose.text, emptyBlocks: [], tableCells: prose.tableCells, callouts: prose.callouts,
            questions: prose.questions, taskItems: prose.taskItems, inlineAtoms: prose.inlineAtoms, blockAtoms: prose.blockAtoms,
            authoredWidgets: prose.authoredWidgets, entityReferenceAtoms: prose.entityReferenceAtoms, mediaAtoms: prose.mediaAtoms,
            suggestionAtoms: prose.suggestionAtoms, mediaImages: images, reading: style) { identity, start, cells in
                let table = RelayTableAttachment(identity: identity, start: start, cells: cells)
                table.handlesLink = { _ in true }
                table.activateLink = link
                return table
            }
        tables = RelayTableSpans(spans: rendered.spans)
        hidden = Set(prose.blockAtoms.filter { $0.control == .anchor }.compactMap { tables.view($0.range.location) })
        passages = document.passages.map { ($0, view(document.ranges(of: $0))) }.filter { !$0.1.isEmpty }
            .sorted { $0.1[0].location < $1.1[0].location }
        stops = document.units.reduce(into: []) { stops, unit in
            let ranges = unit.ranges.compactMap { range in
                tables.view(range) ?? tables.table(containing: range).map { NSRange(location: tables.spans[$0].view, length: 1) }
            }
            guard !ranges.isEmpty, ranges != stops.last?.ranges else { return }
            stops.append((unit, ranges))
        }
        return rendered.text
    }

    /// Paper ranges as the view shows them; text inside a table has no range of its own.
    func view(_ ranges: [NSRange]) -> [NSRange] { ranges.compactMap { tables.view($0) } }

    func shows(_ element: NSTextElement, in manager: NSTextContentManager) -> Bool {
        guard !hidden.isEmpty, let range = element.elementRange else { return true }
        return !hidden.contains(manager.offset(from: manager.documentRange.location, to: range.location))
    }

    /// A checklist item shows the glyph the editor shows, in the palette's secondary colour.
    /// There is no source of Task statuses here, so a linked item reads as a plain one.
    func fragment(for element: NSTextElement) -> NSTextLayoutFragment {
        RelayListElement.fit(element)
        guard let item = element as? NSTextListElement, let checked = item.checklistState else {
            return NSTextLayoutFragment(textElement: element, range: element.elementRange)
        }
        let palette = style?.settings.palette ?? .system
        return RelayChecklistFragment(element: item, color: { $0 == .neutral ? palette.platform(.secondary) : PlatformColor($0.color) }) {
            .checklist(checked: checked)
        }
    }

    func ranges(of target: RelayMarkReadingPosition.Target) -> [NSRange] {
        switch target {
        case .passage(let name): passages.first { $0.passage.name == name }?.ranges ?? []
        case .anchor(let anchor): view(document?.ranges(of: anchor) ?? [])
        case .fragment(let name): view(document?.destination(name).map { [$0] } ?? [])
        }
    }

    /// The first line whose bottom is below `y`, in container coordinates.
    func line(below y: CGFloat, in manager: NSTextLayoutManager?) -> NSRange? {
        guard let geometry = RelayTextKitRanges(manager), let manager else { return nil }
        var found: NSRange?
        let from = manager.textLayoutFragment(for: CGPoint(x: 0, y: max(0, y)))?.rangeInElement.location
        manager.enumerateTextLayoutFragments(from: from, options: [.ensuresLayout]) { fragment in
            let start = geometry.offset(fragment.rangeInElement.location), top = fragment.layoutFragmentFrame.minY
            guard let line = fragment.textLineFragments.first(where: { top + $0.typographicBounds.maxY > y + 1 }) else { return true }
            found = NSRange(location: start + line.characterRange.location, length: line.characterRange.length)
            return false
        }
        return found
    }

    /// The passage a reader would say is at the top when `line` is the first
    /// visible one: the one they just went to, one that begins on the line, or
    /// the one the line continues.
    func passage(at line: NSRange, preferring preferred: String?) -> RelayMarkReadingDocument.Passage? {
        func begins(_ item: (passage: RelayMarkReadingDocument.Passage, ranges: [NSRange])) -> Bool {
            NSLocationInRange(item.ranges[0].location, line)
        }
        return (passages.first { $0.passage.name == preferred && begins($0) } ?? passages.first(where: begins)
            ?? passages.last { $0.ranges.contains { NSLocationInRange(line.location, $0) } }
            ?? passages.last { $0.ranges[0].location <= line.location })?.passage
    }

    /// The shown words of a stop as speech, without the letters that call notes, and those notes.
    func speech(_ ranges: [NSRange], in storage: NSAttributedString) -> (text: NSAttributedString, notes: [RelayMarkReadingDocument.Note]) {
        let spoken = NSMutableAttributedString()
        var notes: [RelayMarkReadingDocument.Note] = []
        for range in ranges where NSMaxRange(range) <= storage.length {
            if spoken.length > 0 { spoken.append(NSAttributedString(string: " ")) }
            storage.enumerateAttributes(in: range) { attributes, run, _ in
                if let note = note(attributes[.link]) { notes.append(note); return }
                var text = (storage.string as NSString).substring(with: run)
                if let attachment = attributes[.attachment] as? NSTextAttachment { text = Self.label(attachment) }
                #if os(macOS)
                let kept = attributes.filter { $0.key == .accessibilityCustomText }
                #else
                let kept = attributes.filter { $0.key == .accessibilityTextCustom }
                #endif
                spoken.append(NSAttributedString(string: text, attributes: kept))
            }
        }
        let steps = try? NSRegularExpression(pattern: "[\\s\u{2003}\u{2028}]+")
        steps?.replaceMatches(in: spoken.mutableString, range: NSRange(location: 0, length: spoken.length), withTemplate: " ")
        while spoken.string.hasPrefix(" ") { spoken.deleteCharacters(in: NSRange(location: 0, length: 1)) }
        while spoken.string.hasSuffix(" ") { spoken.deleteCharacters(in: NSRange(location: spoken.length - 1, length: 1)) }
        return (spoken, notes)
    }

    private static func label(_ attachment: NSTextAttachment) -> String {
        if let table = attachment as? RelayTableAttachment { return table.readable.string }
        if let named = attachment as? any RelayTextAttachmentLabel { return named.label }
        #if os(macOS)
        return attachment.image?.accessibilityDescription ?? ""
        #else
        return attachment.accessibilityLabel ?? ""
        #endif
    }

    /// The note a link in this text calls.
    func note(_ link: Any?) -> RelayMarkReadingDocument.Note? {
        guard let name = Self.fragment(link) else { return nil }
        return document?.notes.first { $0.name == name }
    }

    static func fragment(_ link: Any?) -> String? {
        guard let href = (link as? URL)?.absoluteString ?? link as? String, href.hasPrefix("#") else { return nil }
        return String(href.dropFirst())
    }
}
