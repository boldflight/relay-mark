import RelayMarkEditorCore
import RelayMarkSwift
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Something in the text a person activated.
public enum RelayMarkReadingLink {
    /// A note's caller, and where it is in the reading view, for a popover.
    case note(RelayMarkReadingDocument.Note, at: CGRect)
    case url(URL)
}

/// The space around the text. Zero is flush: the text starts at the view's own edge.
public struct RelayMarkReadingInsets: Equatable, Sendable {
    public var top: CGFloat
    public var horizontal: CGFloat
    public var bottom: CGFloat
    public init(top: CGFloat = 20, horizontal: CGFloat = 20, bottom: CGFloat = 20) {
        self.top = top; self.horizontal = horizontal; self.bottom = bottom
    }
    public static let zero = Self(top: 0, horizontal: 0, bottom: 0)
}

/// Long-form and reference text to read: selectable, never editable, with no
/// editing or section controls. It shows a `RelayMarkReadingDocument` the way
/// `RelayMarkReadingSettings` say, and reports and moves the place through a
/// `RelayMarkReadingPosition`. It keeps its place when it is resized, when the
/// settings change, when the same text gains marks and when text comes or goes
/// above it.
@MainActor
public struct RelayMarkReadingView {
    var document: RelayMarkReadingDocument
    var settings: RelayMarkReadingSettings
    var position: RelayMarkReadingPosition?
    var insets: RelayMarkReadingInsets
    var maximumLineWidth: CGFloat?
    var layout: RelayMarkEditorLayout
    var images: RelayMarkImageStore?
    var onLink: ((RelayMarkReadingLink) -> Bool)?

    /// - Parameters:
    ///   - maximumLineWidth: Longer lines are centred at this width.
    ///   - layout: `.viewport` scrolls itself. `.content` is as tall as its text, inside the host's scroll view.
    ///   - onLink: Return false for the default: go to the note, or open the address.
    public init(_ document: RelayMarkReadingDocument, settings: RelayMarkReadingSettings = .init(),
                position: RelayMarkReadingPosition? = nil, insets: RelayMarkReadingInsets = .init(),
                maximumLineWidth: CGFloat? = nil, layout: RelayMarkEditorLayout = .viewport,
                images: RelayMarkImageStore? = nil, onLink: ((RelayMarkReadingLink) -> Bool)? = nil) {
        self.document = document; self.settings = settings; self.position = position; self.insets = insets
        self.maximumLineWidth = maximumLineWidth; self.layout = layout; self.images = images; self.onLink = onLink
    }

    func update(_ view: RelayMarkReadingTextView, environment: EnvironmentValues) {
        view.insets = insets
        view.maximumLineWidth = maximumLineWidth
        view.readingLayout = layout
        let open = environment.openURL
        view.onLink = { [onLink] link in
            if onLink?(link) == true { return true }
            guard case .url(let url) = link else { return false }
            open(url)
            return true
        }
        view.position = position
        view.show(document, RelayMarkReadingStyle(settings: settings, systemSize: environment.dynamicTypeSize), images: images)
    }
}

/// What both platforms' text views share: showing the text, and keeping, finding and reporting the place.
@MainActor
protocol RelayMarkReadingTextSurface: RelayMarkReadingSurface {
    var reading: RelayMarkReadingText { get }
    var place: RelayMarkReadingPlace { get set }
    var position: RelayMarkReadingPosition? { get }
    var readingLayout: RelayMarkEditorLayout { get }
    var insets: RelayMarkReadingInsets { get }
    var readingStorage: NSTextStorage { get }
    var readingManager: NSTextLayoutManager? { get }
    /// Where the text container starts, in the view.
    var containerOrigin: CGPoint { get }
    /// Whether the view has a width to lay text out in.
    var isLaidOut: Bool { get }
    /// The top of what a person can see, in the view.
    var visibleTop: CGFloat { get }
    /// Scrolls so that `y` in the view is at the visible top, as far as the text allows.
    func scroll(top y: CGFloat, animated: Bool)
}

/// Where the reader is, in a form that survives new text, sizes and settings.
struct RelayMarkReadingPlace: Equatable {
    /// The first visible line's start, and how far into its passage that is. A
    /// passage that begins within the line is kept from its own beginning.
    var offset = 0
    var passage: String?
    var delta = 0
    /// The passage the reader last went to, while its first line stays at the top.
    var chosen: String?
    /// How far below that line's top the visible top was, and the lines it was measured on.
    var past: CGFloat = 0
    var lines: RelayMarkReadingLines?
    /// Where the visible top was once the place was put back. The place stands
    /// until someone scrolls away from there.
    var restoredTop: CGFloat?
}

/// What decides where lines break and how high they are, besides the text.
struct RelayMarkReadingLines: Equatable {
    var width: CGFloat
    var style: RelayMarkReadingStyle?
}

extension RelayMarkReadingTextSurface {
    func frames(_ ranges: [NSRange]) -> [CGRect] {
        guard let geometry = RelayTextKitRanges(readingManager) else { return [] }
        return ranges.flatMap { range in
            if let text = geometry.textRange(range) { geometry.manager.ensureLayout(for: text) }
            return geometry.segmentFrames(range)
        }.filter { (frame: CGRect) in frame.width > 0 }.map { $0.offsetBy(dx: containerOrigin.x, dy: containerOrigin.y) }
    }

    func passageFrames(_ name: String) -> [CGRect] { isLaidOut ? frames(reading.ranges(of: .passage(name))) : [] }

    func moveToPending() {
        guard isLaidOut, reading.document != nil, let position, let pending = position.pending else { return }
        position.pending = nil
        guard let start = reading.ranges(of: pending.target).first else { return }
        if case .passage(let name) = pending.target { place.chosen = name } else { place.chosen = nil }
        place.restoredTop = nil
        align(start.location, animated: pending.animated)
        if !pending.animated { report() }
    }

    /// Lays out the text above `offset`, whose height TextKit otherwise only estimates, then puts its line,
    /// or what is `past` below its top, at the top.
    func align(_ offset: Int, past: CGFloat = 0, animated: Bool = false) {
        guard let geometry = RelayTextKitRanges(readingManager), offset < geometry.length,
              let above = geometry.textRange(NSRange(location: 0, length: offset + 1)),
              let paragraph = geometry.location((readingStorage.string as NSString).paragraphRange(for: NSRange(location: offset, length: 0)).location),
              let below = NSTextRange(location: paragraph, end: geometry.content.documentRange.endLocation) else { return }
        geometry.manager.ensureLayout(for: above)
        // TextKit lays out the visible and the last lines early, at an estimated
        // height, and leaves them there when the text above is laid out.
        geometry.manager.invalidateLayout(for: below)
        geometry.manager.ensureLayout(for: above)
        guard let line = geometry.characterFrame(at: offset) else { return }
        scroll(top: line.minY + containerOrigin.y + past, animated: animated)
    }

    /// The view's height for text that is laid out down to a screen below `y`.
    /// What is further down stays TextKit's estimate, so a book costs no more than its place.
    func heightShowing(_ y: CGFloat, screen: CGFloat) -> CGFloat {
        guard let manager = readingManager else { return 0 }
        let top = y - containerOrigin.y
        // The manager's own bounds can still be the estimate from before.
        var bottom = manager.usageBoundsForTextContainer.maxY, last: CGFloat = 0, ends = true
        let from = manager.textLayoutFragment(for: CGPoint(x: 0, y: max(0, top)))?.rangeInElement.location
        manager.enumerateTextLayoutFragments(from: from, options: [.ensuresLayout]) { fragment in
            last = fragment.layoutFragmentFrame.maxY
            bottom = max(bottom, last)
            ends = last < top + screen
            return ends
        }
        // The text ends on this screen, so its height is known.
        if ends, last > 0 { bottom = last }
        return bottom + insets.top + insets.bottom
    }

    /// Remembers and reports what is at the top.
    func report() {
        guard isLaidOut, let line = reading.line(below: visibleTop - containerOrigin.y, in: readingManager) else { return }
        let passage = reading.passage(at: line, preferring: place.chosen)
        let start = passage.flatMap { reading.ranges(of: .passage($0.name)).first?.location }
        // The line that shows the place starts elsewhere at each width: taking its
        // start for the place would move the reader back with every change.
        if place.restoredTop != visibleTop {
            place = RelayMarkReadingPlace(offset: line.location, passage: passage?.name, delta: max(0, line.location - (start ?? 0)),
                                          chosen: place.chosen == passage?.name ? place.chosen : nil)
            measurePlace(at: line.location)
        }
        // Before the first passage there is none to name.
        let top = start.map { $0 < NSMaxRange(line) } == true ? passage : nil
        if let position, position.top != top { position.top = top }
    }

    private var lines: RelayMarkReadingLines {
        RelayMarkReadingLines(width: readingManager?.textContainer?.size.width ?? 0, style: reading.style)
    }

    private func measurePlace(at offset: Int) {
        let top = RelayTextKitRanges(readingManager)?.characterFrame(at: offset).map { $0.minY + containerOrigin.y }
        place.past = top.map { visibleTop - $0 } ?? 0
        place.lines = lines
    }

    /// Where the remembered place is in the text shown now.
    private var placeOffset: Int {
        let start = place.passage.flatMap { reading.ranges(of: .passage($0)).first?.location }
        return max(0, min(start.map { $0 + place.delta } ?? place.offset, readingStorage.length - 1))
    }

    /// Puts the remembered place back after the text was laid out anew. The same
    /// lines stay exactly where they were; when they break elsewhere, the one
    /// that holds the place starts the page.
    func restorePlace() {
        let offset = placeOffset
        // The start of the text keeps the space above it, until text comes before it.
        guard readingLayout == .viewport, isLaidOut, place.offset > 0 || offset > 0 else { return }
        align(offset, past: place.lines == lines ? place.past : 0)
        holdPlace()
    }

    /// The place stands where the text is now, though it may not be the first line.
    func holdPlace() {
        measurePlace(at: placeOffset)
        place.restoredTop = visibleTop
    }

    /// Activates a link at a view range, or false when nothing took it.
    func activate(_ link: Any, at range: NSRange?, onLink: ((RelayMarkReadingLink) -> Bool)?) -> Bool {
        if let note = reading.note(link), onLink?(.note(note, at: frames(range.map { [$0] } ?? []).first ?? .null)) == true { return true }
        if let name = RelayMarkReadingText.fragment(link) {
            guard let target = reading.ranges(of: .fragment(name)).first else { return false }
            place.chosen = nil
            align(target.location, animated: true)
            return true
        }
        guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return false }
        return onLink?(.url(url)) == true
    }

    /// Renders when something shown changed. Returns whether it did.
    func render(_ document: RelayMarkReadingDocument, _ style: RelayMarkReadingStyle, images: RelayMarkImageStore?,
                link: @escaping (String) -> Void) -> Bool {
        guard reading.needsRender(document, style, imageRevision: images?.revision ?? 0) else { return false }
        if let shown = reading.document, shown.source != document.source { place = RelayMarkReadingPlace() }
        let text = reading.render(document, style, images: images, link: link)
        // Replacing the text moves the scroll view, which reports a place nobody chose.
        let kept = place
        readingStorage.setAttributedString(text)
        place = kept
        return true
    }
}

#if os(macOS)
extension RelayMarkReadingView: NSViewRepresentable {
    public func makeNSView(context: Context) -> NSView {
        let text = RelayMarkReadingTextView.textKit2()
        guard layout == .viewport else { return text }
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = text
        return scroll
    }
    public func updateNSView(_ view: NSView, context: Context) {
        guard let text = Self.text(in: view) else { return }
        update(text, environment: context.environment)
    }
    public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        guard layout == .content, let width = proposal.width, width.isFinite, let text = Self.text(in: nsView) else { return nil }
        return CGSize(width: width, height: text.contentHeight(at: width))
    }
    static func text(in view: NSView) -> RelayMarkReadingTextView? {
        view as? RelayMarkReadingTextView ?? (view as? NSScrollView)?.documentView as? RelayMarkReadingTextView
    }
}

/// The reading view's text: AppKit's own read-only text view on TextKit 2.
@MainActor
final class RelayMarkReadingTextView: NSTextView, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate, NSTextViewDelegate, RelayMarkReadingTextSurface {
    let reading = RelayMarkReadingText()
    var place = RelayMarkReadingPlace()
    var readingLayout: RelayMarkEditorLayout = .viewport
    var insets = RelayMarkReadingInsets() { didSet { if insets != oldValue { measuresAnew = true; needsLayout = true; fitWidth() } } }
    var maximumLineWidth: CGFloat? { didSet { if maximumLineWidth != oldValue { measuresAnew = true; needsLayout = true; fitWidth() } } }
    var onLink: ((RelayMarkReadingLink) -> Bool)?
    var position: RelayMarkReadingPosition? { didSet { position?.surface = self } }
    private var contentStorage: NSTextContentStorage?
    private var observed: NSObjectProtocol?
    /// The width or text changed. AppKit resizes and moves the view until its next layout, which puts the place back.
    private var measuresAnew = false

    static func textKit2() -> RelayMarkReadingTextView {
        let storage = NSTextContentStorage(), manager = NSTextLayoutManager()
        storage.addTextLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        manager.textContainer = container
        let view = Self(frame: .zero, textContainer: container)
        view.contentStorage = storage
        storage.delegate = view
        manager.delegate = view
        view.delegate = view
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.register([.onScrollingOutOfViewport, .onEditingInlineParagraphs],
                      forTextAttachmentViewProviderType: RelayTableAttachmentViewProvider.self)
        return view
    }

    /// Copy, drags and Services write checklist items with a box or check.
    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let visible = RelayListClipboard.leaving(readingStorage, selectedRanges.map(\.rangeValue)) else {
            return super.writeSelection(to: pboard, types: types)
        }
        pboard.clearContents()
        return pboard.writeObjects([visible])
    }

    var readingStorage: NSTextStorage { textStorage ?? NSTextStorage() }
    var readingManager: NSTextLayoutManager? { textLayoutManager }
    var containerOrigin: CGPoint { textContainerOrigin }
    var isLaidOut: Bool { bounds.width > 0 && enclosingScrollView != nil }
    var visibleTop: CGFloat {
        guard let clip = enclosingScrollView?.contentView else { return 0 }
        return convert(CGPoint(x: 0, y: clip.bounds.minY + clip.contentInsets.top), from: clip).y
    }

    /// AppKit's inset is one height for both ends; the origin sets the top one.
    override var textContainerOrigin: NSPoint { NSPoint(x: textContainerInset.width, y: insets.top) }

    func show(_ document: RelayMarkReadingDocument, _ style: RelayMarkReadingStyle, images: RelayMarkImageStore?) {
        let palette = style.settings.palette
        if reading.style?.settings.palette != palette {
            appearance = palette == .night ? NSAppearance(named: .darkAqua) : nil
            backgroundColor = palette.platform(.background)
            drawsBackground = palette != .system
            linkTextAttributes = [.foregroundColor: palette.platform(.link), .cursor: NSCursor.pointingHand]
        }
        let measured = measuresAnew
        measuresAnew = true
        if render(document, style, images: images, link: { [weak self] in _ = self?.follow($0, at: nil) }) {
            needsLayout = true
        } else { measuresAnew = measured }
        moveToPending()
    }

    func follow(_ link: Any, at range: NSRange?) -> Bool { activate(link, at: range, onLink: onLink) }

    private func fitWidth() {
        let horizontal = max(insets.horizontal, maximumLineWidth.map { (bounds.width - $0) / 2 } ?? 0)
        let inset = NSSize(width: horizontal, height: (insets.top + insets.bottom) / 2)
        if textContainerInset != inset { textContainerInset = inset }
    }

    override func setFrameSize(_ size: NSSize) {
        let resized = size.width != frame.width
        if resized { measuresAnew = true }
        super.setFrameSize(size)
        guard resized else { return }
        fitWidth()
        needsLayout = true
        moveToPending()
    }

    func contentHeight(at width: CGFloat) -> CGFloat {
        if frame.width != width { setFrameSize(NSSize(width: width, height: frame.height)) }
        guard let manager = textLayoutManager, let content = manager.textContentManager else { return 0 }
        manager.ensureLayout(for: content.documentRange)
        return manager.usageBoundsForTextContainer.height + insets.top + insets.bottom
    }

    func scroll(top y: CGFloat, animated: Bool) {
        guard let scroll = enclosingScrollView, let document = scroll.documentView else { return }
        let clip = scroll.contentView
        if readingLayout == .viewport {
            // AppKit sets the new height later, and the old one would stop the scroll short.
            let height = heightShowing(y, screen: clip.bounds.height)
            if frame.height < height { super.setFrameSize(NSSize(width: frame.width, height: height)) }
        }
        var bounds = clip.bounds
        bounds.origin.y = convert(CGPoint(x: 0, y: y), to: document).y - clip.contentInsets.top
        bounds = clip.constrainBoundsRect(bounds)
        if animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            clip.animator().setBoundsOrigin(bounds.origin)
        } else { clip.scroll(to: bounds.origin) }
        scroll.reflectScrolledClipView(clip)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observeScrolling()
        moveToPending()
    }
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        observeScrolling()
    }
    private func observeScrolling() {
        if let observed { NotificationCenter.default.removeObserver(observed) }
        observed = nil
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        observed = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.measuresAnew else { return }
                self.report()
            }
        }
    }

    override func layout() {
        super.layout()
        let moves = measuresAnew || position?.pending != nil, animates = position?.pending?.animated == true
        if measuresAnew { restorePlace() }
        measuresAnew = false
        moveToPending()
        // AppKit has drawn the page at the old place, in a view as high as the old text. It draws no other for a scroll during layout.
        // Drawing it can correct AppKit's estimate of the height, for which it scrolls: nobody else did.
        for _ in 0..<3 where moves {
            let top = visibleTop
            measuresAnew = !animates
            super.layout()
            measuresAnew = false
            if animates || visibleTop == top { break }
            restorePlace()
        }
        report()
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        var range = NSRange()
        _ = readingStorage.attribute(.link, at: charIndex, effectiveRange: &range)
        return follow(link, at: range)
    }

    nonisolated func textContentManager(_ manager: NSTextContentManager, shouldEnumerate element: NSTextElement,
                                        options: NSTextContentManager.EnumerationOptions) -> Bool {
        nonisolated(unsafe) let element = element, manager = manager
        return MainActor.assumeIsolated { reading.shows(element, in: manager) }
    }

    nonisolated func textLayoutManager(_ manager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
                                       in element: NSTextElement) -> NSTextLayoutFragment {
        nonisolated(unsafe) let element = element
        nonisolated(unsafe) var fragment: NSTextLayoutFragment?
        MainActor.assumeIsolated { fragment = reading.fragment(for: element) }
        return fragment!
    }

    // MARK: VoiceOver reads the text area in order; this rotor steps through its passages.

    private lazy var passageRotor = NSAccessibilityCustomRotor(
        label: String(localized: "Passages", bundle: .module, comment: "VoiceOver rotor that steps through verses or other numbered passages."), itemSearchDelegate: self)

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        super.accessibilityCustomRotors() + (reading.stops.contains { $0.unit.passage != nil } ? [passageRotor] : [])
    }
}

extension RelayMarkReadingTextView: @MainActor NSAccessibilityCustomRotorItemSearchDelegate {
    func rotor(_ rotor: NSAccessibilityCustomRotor,
               resultFor parameters: NSAccessibilityCustomRotor.SearchParameters) -> NSAccessibilityCustomRotor.ItemResult? {
        let filter = parameters.filterString
        let stops = reading.stops.filter { stop in
            guard let passage = stop.unit.passage else { return false }
            return filter.isEmpty || reading.speech(stop.ranges, in: readingStorage).text.string.localizedStandardContains(filter)
                || passage.label == filter
        }
        let from = parameters.currentItem?.targetRange.location
        let next = switch (parameters.searchDirection, from) {
        case (.next, nil): stops.first
        case (.next, let from?): stops.first { $0.ranges[0].location > from }
        case (_, nil): stops.last
        case (_, let from?): stops.last { $0.ranges[0].location < from }
        }
        guard let next else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: self)
        // One range, so a passage's later stanzas are read on from here.
        result.targetRange = next.ranges[0]
        result.customLabel = reading.speech(next.ranges, in: readingStorage).text.string
        return result
    }
}
#else
extension RelayMarkReadingView: UIViewRepresentable {
    public func makeUIView(context: Context) -> UITextView { RelayMarkReadingTextView.textKit2() }
    public func updateUIView(_ view: UITextView, context: Context) {
        guard let text = view as? RelayMarkReadingTextView else { return }
        update(text, environment: context.environment)
    }
    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard layout == .content, let width = proposal.width, width.isFinite,
              let text = uiView as? RelayMarkReadingTextView else { return nil }
        return CGSize(width: width, height: text.contentHeight(at: width))
    }
}

/// The reading view's text: UIKit's own read-only text view on TextKit 2.
@MainActor
final class RelayMarkReadingTextView: UITextView, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate, UITextViewDelegate, UITextDragDelegate, RelayMarkReadingTextSurface {
    let reading = RelayMarkReadingText()
    var place = RelayMarkReadingPlace()
    var readingLayout: RelayMarkEditorLayout = .viewport {
        didSet { if isScrollEnabled != (readingLayout == .viewport) { isScrollEnabled = readingLayout == .viewport; observeScrolling() } }
    }
    var insets = RelayMarkReadingInsets() { didSet { if insets != oldValue { measuresAnew = true; setNeedsLayout() } } }
    var maximumLineWidth: CGFloat? { didSet { if maximumLineWidth != oldValue { measuresAnew = true; setNeedsLayout() } } }
    var onLink: ((RelayMarkReadingLink) -> Bool)?
    var position: RelayMarkReadingPosition? { didSet { position?.surface = self } }
    private var contentStorage: NSTextContentStorage?
    private var scrolling: NSKeyValueObservation?
    private var laidOutWidth: CGFloat = 0
    private var laidOutMargins = UIEdgeInsets.zero
    /// The text or the space for it changed, so UIKit's next layout measures it and may move it.
    private var measuresAnew = false
    private var stopElements: [RelayMarkReadingElement]?

    static func textKit2() -> RelayMarkReadingTextView {
        let storage = NSTextContentStorage(), manager = NSTextLayoutManager()
        storage.addTextLayoutManager(manager)
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.textContainer = container
        let view = Self(frame: .zero, textContainer: container)
        view.contentStorage = storage
        storage.delegate = view
        manager.delegate = view
        view.delegate = view
        view.textDragDelegate = view
        view.isEditable = false
        view.isSelectable = true
        view.alwaysBounceVertical = true
        // UIKit scrolls a text view's selection above the keyboard. Nobody types here, and once a
        // keyboard has been up it is announced again at every new size of the window.
        NotificationCenter.default.removeObserver(view, name: UIResponder.keyboardDidShowNotification, object: nil)
        view.register([.onScrollingOutOfViewport, .onEditingInlineParagraphs],
                      forTextAttachmentViewProviderType: RelayTableAttachmentViewProvider.self)
        return view
    }

    /// Copy and drags carry checklist items with a box or check.
    override func copy(_ sender: Any?) {
        guard let visible = RelayListClipboard.leaving(textStorage, [selectedRange]) else { return super.copy(sender) }
        RelayListClipboard.write(visible, to: clipboard)
    }
    /// Where Copy writes; tests use a private pasteboard.
    var clipboard: UIPasteboard = .general
    func textDraggableView(_ textDraggableView: UIView & UITextDraggable, itemsForDrag dragRequest: UITextDragRequest) -> [UIDragItem] {
        let range = NSRange(location: offset(from: beginningOfDocument, to: dragRequest.dragRange.start),
                            length: offset(from: dragRequest.dragRange.start, to: dragRequest.dragRange.end))
        guard let visible = RelayListClipboard.leaving(textStorage, [range]) else { return dragRequest.suggestedItems }
        return [UIDragItem(itemProvider: NSItemProvider(object: visible))]
    }

    var readingStorage: NSTextStorage { textStorage }
    var readingManager: NSTextLayoutManager? { textLayoutManager }
    var containerOrigin: CGPoint { CGPoint(x: textContainerInset.left, y: textContainerInset.top) }
    var isLaidOut: Bool { laidOutWidth > 0 }
    private var scroller: UIScrollView? {
        if isScrollEnabled { return self }
        return sequence(first: superview, next: { $0?.superview }).lazy.compactMap { $0 as? UIScrollView }.first { $0.isScrollEnabled }
    }
    var visibleTop: CGFloat {
        guard let scroller else { return 0 }
        return convert(CGPoint(x: 0, y: scroller.contentOffset.y + scroller.adjustedContentInset.top), from: scroller).y
    }

    func show(_ document: RelayMarkReadingDocument, _ style: RelayMarkReadingStyle, images: RelayMarkImageStore?) {
        let palette = style.settings.palette
        if reading.style?.settings.palette != palette {
            overrideUserInterfaceStyle = palette == .night ? .dark : .unspecified
            backgroundColor = palette.platform(.background)
            linkTextAttributes = [.foregroundColor: palette.platform(.link)]
        }
        let measured = measuresAnew
        measuresAnew = true
        if render(document, style, images: images, link: { [weak self] in _ = self?.follow($0, at: nil) }) {
            stopElements = nil
            setNeedsLayout()
            invalidateIntrinsicContentSize()
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        } else { measuresAnew = measured }
        moveToPending()
    }

    func follow(_ link: Any, at range: NSRange?) -> Bool { activate(link, at: range, onLink: onLink) }

    private func fit(width: CGFloat) {
        let horizontal = max(insets.horizontal, maximumLineWidth.map { (width - $0) / 2 } ?? 0)
        let inset = UIEdgeInsets(top: insets.top, left: horizontal, bottom: insets.bottom, right: horizontal)
        if textContainerInset != inset { textContainerInset = inset }
    }

    /// UIKit gives an animated resize its own scroll position back when the
    /// animation ends, after the place was restored. The size changes at once
    /// instead; a move without a new size still animates.
    override var frame: CGRect {
        get { super.frame }
        set { resize(to: newValue.size) { super.frame = newValue } }
    }
    override var bounds: CGRect {
        get { super.bounds }
        set { resize(to: newValue.size) { super.bounds = newValue } }
    }
    private func resize(to size: CGSize, _ change: () -> Void) {
        if size == super.bounds.size { change() } else { UIView.performWithoutAnimation(change) }
    }

    /// A bar or the safe area changed. At the end of a book UIKit moves the text
    /// for that, and nobody scrolled.
    private var marginsMoved: Bool { adjustedContentInset != laidOutMargins && !isTracking && !isDecelerating }

    override func adjustedContentInsetDidChange() {
        super.adjustedContentInsetDidChange()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        let resized = bounds.width != laidOutWidth, moved = marginsMoved, kept = place
        fit(width: bounds.width)
        super.layoutSubviews()
        laidOutMargins = adjustedContentInset
        guard bounds.width > 0 else { return }
        if resized || measuresAnew {
            // Laying out the text moves the offset too: still nobody scrolled.
            measuresAnew = true
            laidOutWidth = bounds.width
            place = kept
            restorePlace()
        } else if moved {
            // The text stays where UIKit left it, so a bar that comes and goes does not jolt the page.
            place = kept
            holdPlace()
        }
        measuresAnew = false
        moveToPending()
        report()
    }

    func contentHeight(at width: CGFloat) -> CGFloat {
        if bounds.width != width { bounds.size.width = width }
        fit(width: width)
        guard let manager = textLayoutManager, let content = manager.textContentManager else { return 0 }
        textContainer.size.width = max(0, width - textContainerInset.left - textContainerInset.right)
        manager.ensureLayout(for: content.documentRange)
        return manager.usageBoundsForTextContainer.height + insets.top + insets.bottom
    }

    func scroll(top y: CGFloat, animated: Bool) {
        guard let scroller else { return }
        let margins = scroller.adjustedContentInset
        let target = convert(CGPoint(x: 0, y: y), to: scroller).y - margins.top
        func furthest() -> CGFloat { max(-margins.top, scroller.contentSize.height + margins.bottom - scroller.bounds.height) }
        if scroller === self {
            // UIKit sets the new height later, in whole points. Until then a shorter old one would stop the
            // scroll, and a taller one would let it past the end, for UIKit to pull back as if someone scrolled.
            let height = heightShowing(y, screen: bounds.height).rounded(.up)
            if contentSize.height != height { contentSize.height = height }
        }
        scroller.setContentOffset(CGPoint(x: scroller.contentOffset.x, y: min(target, furthest())),
                                  animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        observeScrolling()
    }
    private func observeScrolling() {
        scrolling = window == nil ? nil : scroller?.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated {
                // A new width or text moves the offset before it is laid out: nobody scrolled.
                guard let self, !self.measuresAnew, !self.marginsMoved, self.bounds.width == self.laidOutWidth else { return }
                self.report()
            }
        }
    }

    func textView(_ textView: UITextView, primaryActionFor item: UITextItem, defaultAction: UIAction) -> UIAction? {
        guard case .link(let url) = item.content else { return defaultAction }
        let range = item.range
        return UIAction { [weak self] _ in _ = self?.follow(url, at: range) }
    }

    nonisolated func textContentManager(_ manager: NSTextContentManager, shouldEnumerate element: NSTextElement,
                                        options: NSTextContentManager.EnumerationOptions) -> Bool {
        nonisolated(unsafe) let element = element, manager = manager
        return MainActor.assumeIsolated { reading.shows(element, in: manager) }
    }

    nonisolated func textLayoutManager(_ manager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
                                       in element: NSTextElement) -> NSTextLayoutFragment {
        nonisolated(unsafe) let element = element
        nonisolated(unsafe) var fragment: NSTextLayoutFragment?
        MainActor.assumeIsolated { fragment = reading.fragment(for: element) }
        return fragment!
    }

    // MARK: VoiceOver stops once at each passage, in reading order. Text without
    // passages keeps UIKit's own text reading.

    private var readsByPassage: Bool { reading.stops.contains { $0.unit.passage != nil } }

    override var isAccessibilityElement: Bool {
        get { !readsByPassage && super.isAccessibilityElement }
        set { super.isAccessibilityElement = newValue }
    }
    override var accessibilityElements: [Any]? {
        get {
            guard readsByPassage else { return super.accessibilityElements }
            if let stopElements { return stopElements }
            let elements = reading.stops.map { RelayMarkReadingElement(self, stop: $0) }
            stopElements = elements
            return elements
        }
        set { super.accessibilityElements = newValue }
    }
}

/// One verse, heading or paragraph to VoiceOver, framed by TextKit's own lines.
@MainActor
final class RelayMarkReadingElement: UIAccessibilityElement {
    private weak var text: RelayMarkReadingTextView?
    let unit: RelayMarkReadingUnit
    private let ranges: [NSRange]

    init(_ text: RelayMarkReadingTextView, stop: (unit: RelayMarkReadingUnit, ranges: [NSRange])) {
        self.text = text; unit = stop.unit; ranges = stop.ranges
        super.init(accessibilityContainer: text)
        let speech = text.reading.speech(ranges, in: text.readingStorage)
        accessibilityAttributedLabel = speech.text
        accessibilityTraits = unit.heading ? [.staticText, .header] : .staticText
        accessibilityIdentifier = unit.passage?.name
        accessibilityCustomActions = speech.notes.map { note in
            UIAccessibilityCustomAction(name: String(localized: "Note \(note.label)", bundle: .module,
                comment: "VoiceOver action that opens a note; the placeholder is the letter or number that calls it.")) { [weak text] _ in
                text?.follow("#" + note.name, at: nil) ?? false
            }
        }
    }

    private var lines: [CGRect] { text?.frames(ranges) ?? [] }

    override var accessibilityFrameInContainerSpace: CGRect {
        get { lines.reduce(CGRect.null) { $0.union($1) } }
        set {}
    }
    override var accessibilityFrame: CGRect {
        get {
            guard let text else { return .zero }
            let frame = accessibilityFrameInContainerSpace
            return frame.isNull ? .zero : UIAccessibility.convertToScreenCoordinates(frame, in: text)
        }
        set {}
    }
    /// Verses share lines, so the highlight follows the words, not the box around them.
    override var accessibilityPath: UIBezierPath? {
        get {
            guard let text else { return nil }
            let path = UIBezierPath()
            for line in lines { path.append(UIBezierPath(rect: line)) }
            return path.isEmpty ? nil : UIAccessibility.convertToScreenCoordinates(path, in: text)
        }
        set {}
    }

    override func accessibilityElementDidBecomeFocused() {
        guard let text, let line = lines.first else { return }
        text.scrollRectToVisible(line, animated: false)
    }
}
#endif
