import Foundation

/// What an ink mark or a comment is attached to: one contract for both
/// (spec/relaymark/annotations/README.md). An anchor quotes its source, so a
/// host keeps it with the mark, as protected as the mark, and never in the document.
public struct RelayMarkAnchor: Codable, Equatable, Sendable {
    /// The text the anchor was made in.
    public enum Source: Equatable, Sendable {
        /// A living document and the exact replica its Yjs range belongs to.
        case document(id: String, incarnation: String, schema: String, root: String)
        /// One immutable published text; a changed text is another revision.
        case edition(id: String, revision: String)
    }

    /// A UTF-16 offset in one text block; an inline object is one unit.
    public struct Point: Codable, Equatable, Sendable {
        public var blockID: String
        public var offset: Int
        public init(blockID: String, offset: Int) { self.blockID = blockID; self.offset = offset }
        private enum CodingKeys: String, CodingKey { case blockID = "block_id", offset }
    }

    /// The marked words and up to 32 units on each side, inside their own blocks.
    public struct Quote: Codable, Equatable, Sendable {
        public var exact: String
        public var prefix: String
        public var suffix: String
        public init(exact: String, prefix: String, suffix: String) { self.exact = exact; self.prefix = prefix; self.suffix = suffix }
    }

    /// A rectangle in an image or one page, as fractions of its upright size from the top left.
    public struct Region: Codable, Equatable, Sendable {
        public var blockID: String
        public var page: Int?
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        /// The host's identity of the exact image or file.
        public var content: String?
        public init(blockID: String, page: Int? = nil, x: Double, y: Double, width: Double, height: Double, content: String? = nil) {
            self.blockID = blockID; self.page = page; self.x = x; self.y = y
            self.width = width; self.height = height; self.content = content
        }
        private enum CodingKeys: String, CodingKey { case blockID = "block_id", page, x, y, width, height, content }
    }

    public enum Target: Equatable, Sendable {
        case text(start: Point, end: Point, quote: Quote, range: RelayMarkRelativeRange?)
        case block(id: String)
        case region(Region)
    }

    public var source: Source
    public var target: Target

    public init(source: Source, target: Target) { self.source = source; self.target = target }

    private enum CodingKeys: String, CodingKey { case type, source, target }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        guard try fields.decode(String.self, forKey: .type) == "relaymark.anchor" else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: fields, debugDescription: "Unsupported anchor")
        }
        self.init(source: try fields.decode(Source.self, forKey: .source), target: try fields.decode(Target.self, forKey: .target))
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode("relaymark.anchor", forKey: .type)
        try fields.encode(source, forKey: .source)
        try fields.encode(target, forKey: .target)
    }

    /// One identified block of the text the anchor is resolved against.
    public struct Block: Codable, Equatable, Sendable {
        public var id: String
        /// Nil for a block that holds no text of its own.
        public var text: String?
        /// The host's identity of an image's or file's exact bytes.
        public var content: String?
        public init(id: String, text: String?, content: String? = nil) { self.id = id; self.text = text; self.content = content }
    }

    /// Where an anchor is now.
    public struct Resolution: Codable, Equatable, Sendable {
        public enum State: String, Codable, Sendable {
            /// The same words: draw the mark in place.
            case attached
            /// The place is known but its words or image are not the marked ones: show the mark beside it and say so.
            case changed
            /// No place: keep the mark, unattached, until its author chooses one.
            case detached
        }
        public enum Evidence: String, Codable, Sendable { case position, block, quote }
        public enum Reason: String, Codable, Sendable {
            case sourceChanged = "source_changed", textChanged = "text_changed", textMissing = "text_missing"
            case blockMissing = "block_missing", contentChanged = "content_changed"
        }
        public struct Suggestion: Codable, Equatable, Sendable {
            public var start: Point
            public var end: Point
        }
        public var state: State
        public var by: Evidence?
        public var reason: Reason?
        /// The block the mark reads after, or nil when none survives.
        public var blockID: String?
        public var start: Point?
        public var end: Point?
        /// One place to offer the author. Never apply it for them.
        public var suggestion: Suggestion?
        private enum CodingKeys: String, CodingKey { case state, by, reason, blockID = "block_id", start, end, suggestion }
    }

    /// Every identified block of a canonical document in reading order.
    public static func blocks(document: Data) throws -> [Block] {
        try JSONDecoder().decode([Block].self, from: RelayMarkEngineCall.run("anchor_blocks", document))
    }

    /// An anchor on selected text. `range` is the same selection in Yjs, for a living document.
    public static func capture(source: Source, blocks: [Block], start: Point, end: Point, range: RelayMarkRelativeRange? = nil) throws -> RelayMarkAnchor {
        struct Input: Encodable { let source: Source, blocks: [Block], start: Point, end: Point, range: RelayMarkRelativeRange? }
        return try call("capture_anchor", Input(source: source, blocks: blocks, start: start, end: end, range: range))
    }

    /// Where this anchor is now. `start` and `end` are what its Yjs range resolves to in the current
    /// replica, nil when a position is gone; an edition needs neither.
    public func resolve(source: Source, blocks: [Block], start: Point? = nil, end: Point? = nil) throws -> Resolution {
        struct Positions: Encodable { let start: Point?, end: Point? }
        struct Input: Encodable { let anchor: RelayMarkAnchor, source: Source, blocks: [Block], positions: Positions }
        return try Self.call("resolve_anchor", Input(anchor: self, source: source, blocks: blocks, positions: Positions(start: start, end: end)))
    }

    /// The one reading order of resolved marks: which read after each block, and which have no block.
    public struct ReadingOrder: Codable, Equatable, Sendable {
        public struct Item: Codable, Equatable, Sendable {
            public var blockID: String
            public var annotationIDs: [String]
            private enum CodingKeys: String, CodingKey { case blockID = "block_id", annotationIDs = "annotation_ids" }
        }
        public var items: [Item]
        public var unattached: [String]
    }

    public static func readingOrder(blocks: [Block], annotations: [(id: String, order: Int, resolution: Resolution)]) throws -> ReadingOrder {
        struct Entry: Encodable { let id: String, order: Int, resolution: Resolution }
        struct Input: Encodable { let blocks: [Block], annotations: [Entry] }
        return try call("order_annotations", Input(blocks: blocks, annotations: annotations.map { Entry(id: $0.id, order: $0.order, resolution: $0.resolution) }))
    }

    fileprivate static func call<Answer: Decodable>(_ job: String, _ input: some Encodable) throws -> Answer {
        try JSONDecoder().decode(Answer.self, from: RelayMarkEngineCall.run(job, JSONEncoder().encode(input)))
    }
}

extension RelayMarkAnchor.Source: Codable {
    private enum CodingKeys: String, CodingKey { case kind, id, incarnation, schema, root, revision }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let id = try fields.decode(String.self, forKey: .id)
        switch try fields.decode(String.self, forKey: .kind) {
        case "document":
            self = .document(id: id, incarnation: try fields.decode(String.self, forKey: .incarnation),
                             schema: try fields.decode(String.self, forKey: .schema), root: try fields.decode(String.self, forKey: .root))
        case "edition": self = .edition(id: id, revision: try fields.decode(String.self, forKey: .revision))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: fields, debugDescription: "Unsupported anchor source")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .document(id, incarnation, schema, root):
            try fields.encode("document", forKey: .kind); try fields.encode(id, forKey: .id)
            try fields.encode(incarnation, forKey: .incarnation); try fields.encode(schema, forKey: .schema)
            try fields.encode(root, forKey: .root)
        case let .edition(id, revision):
            try fields.encode("edition", forKey: .kind); try fields.encode(id, forKey: .id)
            try fields.encode(revision, forKey: .revision)
        }
    }
}

extension RelayMarkAnchor.Target: Codable {
    private enum CodingKeys: String, CodingKey { case kind, start, end, quote, range, blockID = "block_id" }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        switch try fields.decode(String.self, forKey: .kind) {
        case "text":
            self = .text(start: try fields.decode(RelayMarkAnchor.Point.self, forKey: .start), end: try fields.decode(RelayMarkAnchor.Point.self, forKey: .end),
                         quote: try fields.decode(RelayMarkAnchor.Quote.self, forKey: .quote),
                         range: try fields.decodeIfPresent(RelayMarkRelativeRange.self, forKey: .range))
        case "block": self = .block(id: try fields.decode(String.self, forKey: .blockID))
        case "region": self = .region(try RelayMarkAnchor.Region(from: decoder))
        default: throw DecodingError.dataCorruptedError(forKey: .kind, in: fields, debugDescription: "Unsupported anchor target")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .text(start, end, quote, range):
            try fields.encode("text", forKey: .kind); try fields.encode(start, forKey: .start); try fields.encode(end, forKey: .end)
            try fields.encode(quote, forKey: .quote); try fields.encodeIfPresent(range, forKey: .range)
        case let .block(id): try fields.encode("block", forKey: .kind); try fields.encode(id, forKey: .blockID)
        case let .region(region): try fields.encode("region", forKey: .kind); try region.encode(to: encoder)
        }
    }
}

/// Whether a drawing still fits over its target after the text reflowed.
public enum RelayMarkDrawingPlacement: Equatable, Sendable {
    /// Draw it over the target at this even scale.
    case over(scale: Double)
    /// Show it whole beside the block; it no longer fits the words.
    case beside(scale: Double)

    /// A target's layout as the platform's own text layout reports it, from the target's top left.
    public struct Layout: Codable, Equatable, Sendable {
        /// `text`: size is the target's font size. `box`: size is the shown width of the image or page.
        public enum Basis: String, Codable, Sendable { case text, box }
        public struct Line: Codable, Equatable, Sendable {
            public var x: Double, y: Double, width: Double, height: Double
            public init(x: Double, y: Double, width: Double, height: Double) { self.x = x; self.y = y; self.width = width; self.height = height }
        }
        public var basis: Basis
        public var size: Double
        public var lines: [Line]
        public init(basis: Basis, size: Double, lines: [Line]) { self.basis = basis; self.size = size; self.lines = lines }
    }

    public init(state: RelayMarkAnchor.Resolution.State, captured: Layout, current: Layout) throws {
        struct Input: Encodable { let state: RelayMarkAnchor.Resolution.State, captured: Layout, current: Layout }
        struct Answer: Decodable { let placement: String, scale: Double }
        let answer: Answer = try RelayMarkAnchor.call("place_drawing", Input(state: state, captured: captured, current: current))
        self = answer.placement == "over" ? .over(scale: answer.scale) : .beside(scale: answer.scale)
    }
}
