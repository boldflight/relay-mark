import Foundation
import RelayMarkCollaboration
import RelayMarkProseProjection
import RelayMarkSwift

/// One published text, ready to read: its words, its passages and its notes.
/// Make it once for each text; it needs no collaborative replica.
public struct RelayMarkReadingDocument: Equatable {
    public typealias Passage = RelayMarkReadingOutline.Passage
    public typealias Note = RelayMarkReadingOutline.Note

    /// The edition anchors on this text name. Another revision is another text.
    public let source: RelayMarkAnchor.Source
    public let passages: [Passage]
    public let notes: [Note]
    /// Every identified block, as `RelayMarkAnchor` captures and resolves against.
    public let blocks: [RelayMarkAnchor.Block]

    let data: Data
    let prose: RelayMarkCollaborativeProse
    /// Each text block's place in the prose, by block id.
    private let blockRanges: [String: NSRange]
    private let destinations: [String: NSRange]

    public static func == (left: Self, right: Self) -> Bool { left.source == right.source && left.data == right.data }

    /// `document` is canonical RelayMark JSON.
    public init(_ document: Data, source: RelayMarkAnchor.Source) throws {
        data = document
        self.source = source
        let outline = try RelayMarkReadingOutline(document: document)
        passages = outline.passages; notes = outline.notes
        blocks = try RelayMarkAnchor.blocks(document: document)
        let snapshot = try RelayMarkSourceCodec.documentToSnapshot(document)
        prose = try RelayMarkCollaborativeProse(snapshot: snapshot, dialect: .rich, codecValidated: true)

        let root = try JSONSerialization.jsonObject(with: snapshot) as? [String: Any]
        func node(_ path: [Int]) -> [String: Any]? {
            path.reduce(root) { node, index in
                let children = node?["children"] as? [[String: Any]] ?? []
                return children.indices.contains(index) ? children[index] : nil
            }
        }
        let places = Array(zip(prose.blockPaths, prose.blockRanges))
        blockRanges = Dictionary(places.compactMap { path, range in
            ((node(path)?["attributes"] as? [String: Any])?["relaymarkId"] as? String).map { ($0, range) }
        }, uniquingKeysWith: { first, _ in first })

        struct Destination: Decodable { let name: String; let source_path: [Int] }
        let hidden = Set(prose.blockAtoms.filter { $0.control == .anchor }.map(\.range.location))
        let named = try JSONDecoder().decode([Destination].self, from: RelayMarkSourceCodec.paperDocumentDestinations(document: document))
        destinations = Dictionary(named.compactMap { destination in
            places.first { !$0.0.lexicographicallyPrecedes(destination.source_path) && !hidden.contains($0.1.location) }
                .map { (destination.name, $0.1) }
        }, uniquingKeysWith: { first, _ in first })
    }

    public func passage(named name: String) -> Passage? { passages.first { $0.name == name } }

    /// The one anchor contract, for a mark or comment on a passage.
    public func anchor(for passage: Passage) throws -> RelayMarkAnchor {
        try .capture(source: source, blocks: blocks, passage: passage)
    }

    /// The words an anchor marks here, or nil when they are not in this text.
    func ranges(of anchor: RelayMarkAnchor) -> [NSRange] {
        guard let place = try? anchor.resolve(source: source, blocks: blocks), place.state != .detached else { return [] }
        if let start = place.start.flatMap(offset), let end = place.end.flatMap(offset), start < end {
            return [NSRange(location: start, length: end - start)]
        }
        return place.blockID.flatMap { blockRanges[$0] }.map { [$0] } ?? []
    }

    func ranges(of passage: Passage) -> [NSRange] {
        passage.ranges.compactMap { range in
            blockRanges[range.blockID].map { NSRange(location: $0.location + range.start, length: range.end - range.start) }
        }
    }

    /// Where a link to `#fragment` in this text goes: a heading, or what follows an anchor.
    func destination(_ fragment: String) -> NSRange? { destinations[fragment] }

    private func offset(_ point: RelayMarkAnchor.Point) -> Int? { blockRanges[point.blockID].map { $0.location + point.offset } }
}

/// One stop in the reading order: what VoiceOver reads as a whole.
struct RelayMarkReadingUnit: Equatable {
    var passage: RelayMarkReadingDocument.Passage?
    var heading = false
    var ranges: [NSRange]
}

extension RelayMarkReadingDocument {
    /// The text as reading stops, first to last: each heading, each passage
    /// whole even across stanzas, and any other text by its block.
    var units: [RelayMarkReadingUnit] {
        let text = String(prose.text.characters) as NSString
        let headings = Set(prose.headings.map(\.range.location))
        let anchors = Set(prose.blockAtoms.filter { $0.control == .anchor }.map(\.range.location))
        let marked = passages.flatMap { passage in ranges(of: passage).map { (passage, $0) } }.sorted { $0.1.location < $1.1.location }
        var units: [RelayMarkReadingUnit] = [], next = 0
        func add(_ range: NSRange, _ passage: Passage? = nil, heading: Bool = false) {
            guard range.length > 0, !text.substring(with: range).allSatisfy(\.isWhitespace) else { return }
            if let passage, units.last?.passage?.name == passage.name { units[units.count - 1].ranges.append(range); return }
            units.append(RelayMarkReadingUnit(passage: passage, heading: heading, ranges: [range]))
        }
        for block in prose.blockRanges where !anchors.contains(block.location) {
            let heading = headings.contains(block.location)
            var start = block.location
            while next < marked.count, marked[next].1.location < NSMaxRange(block) {
                let (passage, range) = marked[next]
                next += 1
                // Passages may overlap; each character is read once.
                guard NSMaxRange(range) > start else { continue }
                let from = max(start, range.location)
                add(NSRange(location: start, length: from - start), heading: heading)
                add(NSRange(location: from, length: NSMaxRange(range) - from), passage, heading: heading)
                start = NSMaxRange(range)
            }
            add(NSRange(location: start, length: max(0, NSMaxRange(block) - start)), heading: heading)
        }
        return units
    }
}
