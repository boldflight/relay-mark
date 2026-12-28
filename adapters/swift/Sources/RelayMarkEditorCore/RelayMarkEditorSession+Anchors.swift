import Foundation
import RelayMarkNativeCollaboration
import RelayMarkProseProjection
import RelayMarkSwift

/// Anchors for a host's marks and comments on the open paper
/// (spec/relaymark/annotations/README.md). They need permission to read the
/// paper, never to edit it.
extension RelayMarkEditorSession {
    public enum AnchorFailure: Error, Equatable {
        /// No words are selected.
        case nothingSelected
        /// The source is not a living document, or the paper holds input that
        /// is not in the shared document yet. Try again once it is saved.
        case unavailable
    }

    /// An anchor on the selected words. `source` names this replica exactly as
    /// the host negotiated it: document id, incarnation, schema and root.
    public func captureAnchor(source: RelayMarkAnchor.Source) throws -> RelayMarkAnchor {
        try requireAnchorReplica(source)
        guard let selection = nativeSelection, selection.length > 0 else { throw AnchorFailure.nothingSelected }
        let blocks = try anchorBlocks()
        let texts = Dictionary(blocks.compactMap { block in block.text.map { (block.id, $0) } }, uniquingKeysWith: { first, _ in first })
        var start: RelayMarkAnchor.Point?, end: RelayMarkAnchor.Point?
        for place in try anchorPlaces() {
            let marked = NSIntersectionRange(place.range, selection)
            guard marked.length > 0, let id = place.id, let text = texts[id] else { continue }
            // Offsets are the same in both only while the paper shows each inline object as one unit.
            guard text.utf16.count == place.range.length else { throw AnchorFailure.unavailable }
            start = start ?? .init(blockID: id, offset: marked.location - place.range.location)
            end = .init(blockID: id, offset: NSMaxRange(marked) - place.range.location)
        }
        guard let start, let end else { throw AnchorFailure.nothingSelected }
        return try .capture(source: source, blocks: blocks, start: start, end: end, range: document.anchorRange(from: start, to: end))
    }

    /// Where an anchor is in the paper now. `source` names the open replica; an
    /// anchor made in another one is detached. `content` is the host's identity
    /// of each image or file by block id, which a region anchor is checked against.
    public func resolveAnchor(_ anchor: RelayMarkAnchor, source: RelayMarkAnchor.Source,
                              content: [String: String] = [:]) throws -> RelayMarkAnchor.Resolution {
        try requireAnchorReplica(source)
        var start: RelayMarkAnchor.Point?, end: RelayMarkAnchor.Point?
        // Yjs positions mean nothing in another replica.
        if anchor.source == source, case let .text(_, _, _, range?) = anchor.target {
            start = try document.anchorPoint(range.anchor)
            end = try document.anchorPoint(range.head)
        }
        let blocks = try anchorBlocks().map { RelayMarkAnchor.Block(id: $0.id, text: $0.text, content: content[$0.id]) }
        return try anchor.resolve(source: source, blocks: blocks, start: start, end: end)
    }

    /// Selects what an anchor marks and moves to it, unfolding its section, only
    /// while it is attached. A changed or detached anchor moves nothing: show its
    /// mark beside `blockID`, and offer `suggestion` without applying it.
    /// Revealing is reading: on iPhone and iPad it never brings up the keyboard.
    @discardableResult
    public func revealAnchor(_ anchor: RelayMarkAnchor, source: RelayMarkAnchor.Source,
                             content: [String: String] = [:]) throws -> RelayMarkAnchor.Resolution {
        let resolution = try resolveAnchor(anchor, source: source, content: content)
        guard resolution.state == .attached else { return resolution }
        guard let range = try paperRange(of: resolution) else { throw AnchorFailure.unavailable }
        setNativeSelection(range)
        focusRequest = .reveal
        onFocusRequest?()
        return resolution
    }

    private func requireAnchorReplica(_ source: RelayMarkAnchor.Source) throws {
        guard case .document = source, !isInvalidated, isSupported, pending == nil, activeComposition == nil else {
            throw AnchorFailure.unavailable
        }
    }

    private func anchorBlocks() throws -> [RelayMarkAnchor.Block] {
        try RelayMarkAnchor.blocks(document: document.authoredDocument())
    }

    /// The paper's blocks in reading order, each with its identity.
    private func anchorPlaces() throws -> [(id: String?, path: [Int], range: NSRange)] {
        let ids = Dictionary(try document.identifiedBlockPaths().map { ($0.path, $0.id) }, uniquingKeysWith: { first, _ in first })
        let projection = try projection()
        return zip(projection.blockPaths, projection.blockRanges).map { path, range in (id: ids[path], path: path, range: range) }
    }

    private func paperRange(of resolution: RelayMarkAnchor.Resolution) throws -> NSRange? {
        let places = try anchorPlaces()
        if let start = resolution.start, let end = resolution.end {
            guard let first = places.first(where: { $0.id == start.blockID })?.range,
                  let last = places.first(where: { $0.id == end.blockID })?.range else { return nil }
            let from = first.location + start.offset
            return NSRange(location: from, length: last.location + end.offset - from)
        }
        // A whole block, such as a list item, may hold several.
        guard let id = resolution.blockID, let path = try document.identifiedBlockPaths().first(where: { $0.id == id })?.path else { return nil }
        let held = places.filter { $0.path.starts(with: path) }.map(\.range)
        return held.dropFirst().reduce(held.first) { whole, next in whole.map { NSUnionRange($0, next) } }
    }
}
