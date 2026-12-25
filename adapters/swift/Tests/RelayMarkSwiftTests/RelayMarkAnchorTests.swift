import Foundation
import Testing
@testable import RelayMarkSwift

/// The shared anchor contract through the Swift types, so an iPad and a browser agree on where a mark is.
struct RelayMarkAnchorTests {
    private struct Cases: Decodable { let cases: [Case] }
    private struct Case: Decodable {
        let name: String, job: String, input: Input
        let expected: Expected?
        let expectedError: String?
        private enum CodingKeys: String, CodingKey { case name, job, input, expected, expectedError = "expected_error" }
        init(from decoder: any Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            name = try fields.decode(String.self, forKey: .name)
            job = try fields.decode(String.self, forKey: .job)
            expectedError = try fields.decodeIfPresent(String.self, forKey: .expectedError)
            switch job {
            case "capture_anchor":
                input = .capture(try fields.decode(Capture.self, forKey: .input))
                expected = try fields.decodeIfPresent(RelayMarkAnchor.self, forKey: .expected).map(Expected.anchor)
            case "resolve_anchor":
                // The one unsupported target has no Swift value: decoding it is the refusal.
                input = (try? fields.decode(Resolve.self, forKey: .input)).map(Input.resolve) ?? .undecodable
                expected = try fields.decodeIfPresent(RelayMarkAnchor.Resolution.self, forKey: .expected).map(Expected.resolution)
            case "order_annotations":
                input = .order(try fields.decode(Order.self, forKey: .input))
                expected = try fields.decodeIfPresent(RelayMarkAnchor.ReadingOrder.self, forKey: .expected).map(Expected.order)
            case "place_drawing":
                input = .place(try fields.decode(Place.self, forKey: .input))
                expected = try fields.decodeIfPresent(Placement.self, forKey: .expected).map(Expected.placement)
            default:
                input = .other
                expected = nil
            }
        }
    }
    private enum Input { case capture(Capture), resolve(Resolve), order(Order), place(Place), undecodable, other }
    private enum Expected: Equatable { case anchor(RelayMarkAnchor), resolution(RelayMarkAnchor.Resolution), order(RelayMarkAnchor.ReadingOrder), placement(Placement) }
    private struct Capture: Decodable {
        let source: RelayMarkAnchor.Source, blocks: [RelayMarkAnchor.Block], start: RelayMarkAnchor.Point, end: RelayMarkAnchor.Point
        let range: RelayMarkRelativeRange?
    }
    private struct Resolve: Decodable {
        struct Positions: Decodable { let start: RelayMarkAnchor.Point?, end: RelayMarkAnchor.Point? }
        let anchor: RelayMarkAnchor, source: RelayMarkAnchor.Source, blocks: [RelayMarkAnchor.Block], positions: Positions?
    }
    private struct Order: Decodable {
        struct Entry: Decodable { let id: String, order: Int?, resolution: RelayMarkAnchor.Resolution }
        let blocks: [RelayMarkAnchor.Block], annotations: [Entry]
    }
    private struct Place: Decodable {
        let state: RelayMarkAnchor.Resolution.State, captured: RelayMarkDrawingPlacement.Layout, current: RelayMarkDrawingPlacement.Layout
    }
    private struct Placement: Decodable, Equatable { let placement: String, scale: Double }

    private func fixture(_ name: String) throws -> Data {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return try Data(contentsOf: root.appendingPathComponent("spec/relaymark/annotations/\(name)"))
    }

    private func run(_ input: Input) throws -> Expected? {
        switch input {
        case let .capture(value):
            return .anchor(try RelayMarkAnchor.capture(source: value.source, blocks: value.blocks, start: value.start, end: value.end, range: value.range))
        case let .resolve(value):
            // Through the wire form, as a mark that came from another device.
            let anchor = try JSONDecoder().decode(RelayMarkAnchor.self, from: JSONEncoder().encode(value.anchor))
            return .resolution(try anchor.resolve(source: value.source, blocks: value.blocks, start: value.positions?.start, end: value.positions?.end))
        case let .order(value):
            return .order(try RelayMarkAnchor.readingOrder(blocks: value.blocks, annotations: value.annotations.map { ($0.id, $0.order ?? 0, $0.resolution) }))
        case let .place(value):
            switch try RelayMarkDrawingPlacement(state: value.state, captured: value.captured, current: value.current) {
            case let .over(scale): return .placement(Placement(placement: "over", scale: scale))
            case let .beside(scale): return .placement(Placement(placement: "beside", scale: scale))
            }
        case .undecodable: throw CocoaError(.coderReadCorrupt)
        case .other: return nil
        }
    }

    @Test func everySharedCaseAnswersAsTheContractSays() throws {
        let cases = try JSONDecoder().decode(Cases.self, from: fixture("anchors-v1.json")).cases
        for item in cases where item.job != "anchor_blocks" {
            if item.expectedError != nil {
                #expect(throws: (any Error).self, "\(item.name)") { _ = try run(item.input) }
            } else {
                #expect(try run(item.input) == item.expected, "\(item.name)")
            }
        }
    }

    @Test func documentBlocksReadInOrder() throws {
        let object = try #require(try JSONSerialization.jsonObject(with: fixture("anchors-v1.json")) as? [String: Any])
        let item = try #require((object["cases"] as? [[String: Any]])?.first { $0["job"] as? String == "anchor_blocks" })
        let document = try JSONSerialization.data(withJSONObject: try #require(item["input"]))
        let expected = try JSONSerialization.data(withJSONObject: try #require(item["expected"]))
        #expect(try RelayMarkAnchor.blocks(document: document) == JSONDecoder().decode([RelayMarkAnchor.Block].self, from: expected))
    }
}
