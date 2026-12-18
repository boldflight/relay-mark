#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The host's colours for the paper's prose.
public enum RelayMarkEditorAppearance {
    #if os(macOS)
    public typealias Color = NSColor
    #else
    public typealias Color = UIColor
    #endif

    /// Body and heading text, such as Relay's ink (#1C1917 light, #E9E9EB dark). Nil uses the
    /// system label colour. Set it once at launch, before any editor appears. Give an adaptive
    /// colour: it resolves for each appearance as it draws, at rest, while editing and in typed
    /// text. Subdued text (agent-written, checked tasks) keeps the system's secondary colour.
    nonisolated(unsafe) public static var textColor: Color?

    /// `textColor` when the host set one, else the system label colour.
    static func resolvedTextColor(_ host: Color?) -> Color {
        if let host { return host }
        #if os(macOS)
        return .labelColor
        #else
        return .label
        #endif
    }
}
