import Foundation
import Testing
@testable import RelayMarkSwift

/// The shared long-form cases through the Swift types, so an iPhone and the web name the same verses.
struct RelayMarkReadingOutlineTests {
    private struct Case { let name: String, input: Data, expected: Data }

    private static func cases() throws -> [Case] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("spec/relaymark/reading/long-form-v1.json"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["cases"] as? [[String: Any]]).map {
            Case(name: try #require($0["name"] as? String), input: try JSONSerialization.data(withJSONObject: try #require($0["input"])),
                 expected: try JSONSerialization.data(withJSONObject: try #require($0["expected"])))
        }
    }

    @Test func everySharedCase() throws {
        for item in try Self.cases() {
            let expected = try JSONDecoder().decode(RelayMarkReadingOutline.self, from: item.expected)
            #expect(try RelayMarkReadingOutline(document: item.input) == expected, "\(item.name)")
        }
    }

    // Bug caught: a verse split across two stanzas anchoring only its first
    // half, so a comment on it would quote half a sentence.
    @Test func aPassageAcrossBlocksAnchorsWhole() throws {
        let psalm = try #require(try Self.cases().first)
        let blocks = try RelayMarkAnchor.blocks(document: psalm.input)
        let verse = try #require(try RelayMarkReadingOutline(document: psalm.input).passages.last)
        let source = RelayMarkAnchor.Source.edition(id: "psalm", revision: "1")
        let anchor = try RelayMarkAnchor.capture(source: source, blocks: blocks, passage: verse)
        guard case let .text(start, end, quote, nil) = anchor.target else { Issue.record("Expected text"); return }
        #expect(start.blockID != end.blockID)
        #expect(quote.exact.hasPrefix("3\u{A0}He restoreth my soul:\n"))
        #expect(quote.exact.hasSuffix("for his name’s sake."))
        #expect(try anchor.resolve(source: source, blocks: blocks).state == .attached)
    }
}
