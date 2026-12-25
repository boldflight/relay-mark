import CoreGraphics
import Observation
import RelayMarkSwift

/// Where a person is in a reading view, and the way to move them. Hold one for
/// each view, as SwiftUI's own `ScrollPosition` is held.
@MainActor
@Observable
public final class RelayMarkReadingPosition {
    enum Target: Equatable { case passage(String), anchor(RelayMarkAnchor), fragment(String) }

    /// The passage at the top of the visible text: a verse, or a chapter's
    /// heading when the document names it as a passage. Nil before the first one.
    public internal(set) var top: RelayMarkReadingDocument.Passage?

    @ObservationIgnored weak var surface: (any RelayMarkReadingSurface)?
    /// A place asked for before the text was laid out.
    @ObservationIgnored var pending: (target: Target, animated: Bool)?

    public init() {}

    /// Brings a passage to the top of the visible text. Works before the view
    /// appears; an unknown name does nothing.
    public func scroll(to passage: String, animated: Bool = false) { go(.passage(passage), animated) }

    /// Brings the words of an anchor to the top of the visible text.
    public func scroll(to anchor: RelayMarkAnchor, animated: Bool = false) { go(.anchor(anchor), animated) }

    /// The lines of a passage in the reading view's own coordinates, for a
    /// popover or a mark drawn over it. Empty when it is not laid out.
    public func frames(of passage: String) -> [CGRect] { surface?.passageFrames(passage) ?? [] }

    private func go(_ target: Target, _ animated: Bool) {
        pending = (target, animated)
        surface?.moveToPending()
    }
}

@MainActor
protocol RelayMarkReadingSurface: AnyObject {
    func moveToPending()
    func passageFrames(_ name: String) -> [CGRect]
}
