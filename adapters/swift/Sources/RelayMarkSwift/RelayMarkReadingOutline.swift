import Foundation

/// The passages and notes of long-form and reference text, in reading order
/// (spec/relaymark/reading/README.md).
public struct RelayMarkReadingOutline: Codable, Equatable, Sendable {
    /// A named place a reader can go to: a verse, a clause, a chapter heading.
    public struct Passage: Codable, Equatable, Identifiable, Sendable {
        /// UTF-16 offsets in one text block, as in an anchor.
        public struct Range: Codable, Equatable, Sendable {
            public var blockID: String
            public var start: Int
            public var end: Int
            private enum CodingKeys: String, CodingKey { case blockID = "block_id", start, end }
        }
        /// The publisher's stable name, such as `JHN.3.16`.
        public var name: String
        /// What a person calls it, such as `16`.
        public var label: String?
        /// More than one when the passage runs on into other blocks.
        public var ranges: [Range]
        public var id: String { name }
    }

    /// A note at the end of the text, and the words of its caller.
    public struct Note: Codable, Equatable, Identifiable, Sendable {
        /// The fragment its caller links to, without `#`.
        public var name: String
        public var label: String
        public var blockIDs: [String]
        public var text: String
        public var id: String { name }
        private enum CodingKeys: String, CodingKey { case name, label, blockIDs = "block_ids", text }
    }

    public var passages: [Passage]
    public var notes: [Note]

    /// The outline of a canonical document.
    public init(document: Data) throws {
        self = try JSONDecoder().decode(Self.self, from: RelayMarkEngineCall.run("reading_outline", document))
    }
}

public extension RelayMarkAnchor {
    /// The anchor a mark or comment on a whole passage uses.
    static func capture(source: Source, blocks: [Block], passage: RelayMarkReadingOutline.Passage) throws -> RelayMarkAnchor {
        guard let first = passage.ranges.first, let last = passage.ranges.last else { throw RelayMarkSourceCodec.Failure.invalidAuthoredDocument }
        return try capture(source: source, blocks: blocks, start: Point(blockID: first.blockID, offset: first.start),
                           end: Point(blockID: last.blockID, offset: last.end))
    }
}
