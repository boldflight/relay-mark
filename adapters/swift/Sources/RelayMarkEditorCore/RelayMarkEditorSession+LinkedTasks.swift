import Foundation

/// A checklist item linked to a Task shows the Task's status in place of its
/// checkbox: the text view draws the glyph where TextKit placed the item's marker.
/// The host supplies statuses and reports when they change.
extension RelayMarkEditorSession {
    /// The status `entityID`'s item shows, asking the host once per change.
    package func linkedTaskStatus(entityID: String, checked: Bool) -> RelayMarkTaskGlyph? {
        let key = LinkedTaskKey(entityID: entityID, checked: checked)
        if let known = linkedTaskStatuses[key] { return known }
        let status = linkedTaskStatus?(entityID, checked)
        linkedTaskStatuses[key] = status
        return status
    }

    /// The host's Tasks changed (its local replica published): linked items ask again and redraw.
    /// It costs one redraw, never a re-render of the paper's text, and nothing
    /// while no linked item has been drawn.
    public func linkedTasksChanged() {
        guard !linkedTaskStatuses.isEmpty else { return }
        linkedTaskStatuses.removeAll()
        linkedTaskRevision &+= 1
    }
}
