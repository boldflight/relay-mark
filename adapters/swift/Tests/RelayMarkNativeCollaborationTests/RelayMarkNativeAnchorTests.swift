import Foundation
import Testing
import RelayMarkSwift
@testable import RelayMarkNativeCollaboration

/// A mark made in the browser, over real Yjs edits from two people, resolved by the native document.
struct RelayMarkNativeAnchorTests {
    private struct Fixture: Decodable {
        struct Case: Decodable {
            let name: String, updates: [Data], blocks: [RelayMarkAnchor.Block], expected: RelayMarkAnchor.Resolution
        }
        let source: RelayMarkAnchor.Source, seed: Data, anchor: RelayMarkAnchor, cases: [Case]
    }

    @MainActor @Test func aBrowserAnchorResolvesTheSameNatively() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: root.appendingPathComponent("spec/relaymark/annotations/anchors-yjs-v1.json")))
        guard case let .text(_, _, _, range?) = fixture.anchor.target else { Issue.record("The fixture anchor has no Yjs range"); return }
        for item in fixture.cases {
            for updates in [item.updates, item.updates.reversed()] {
                let document = RelayMarkNativeDocument()
                for update in [fixture.seed] + updates { _ = try document.applyUpdate(update) }
                let resolution = try fixture.anchor.resolve(source: fixture.source, blocks: item.blocks,
                    start: document.anchorPoint(range.anchor), end: document.anchorPoint(range.head))
                #expect(resolution == item.expected, "\(item.name)")
            }
        }
    }
}
