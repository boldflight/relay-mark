import Foundation
import SwiftUI
import Testing
import RelayMarkSwift
@testable import RelayMarkEditor
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The shared psalm and gospel chapter through the reading view, on the platform's own text view.
@MainActor
struct RelayMarkReadingTests {
    private static var spec: URL {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("spec/relaymark/reading")
    }

    static func document(_ name: String, revision: String = "1") throws -> RelayMarkReadingDocument {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: spec.appendingPathComponent("long-form-v1.json"))) as? [String: Any]
        let item = try #require((file?["cases"] as? [[String: Any]])?.first { $0["name"] as? String == name })
        return try RelayMarkReadingDocument(JSONSerialization.data(withJSONObject: #require(item["input"])),
                                            source: .edition(id: name, revision: revision))
    }

    /// A reading view on screen at a size, and its position.
    @MainActor final class Shown {
        let text = RelayMarkReadingTextView.textKit2()
        let position = RelayMarkReadingPosition()
        #if os(macOS)
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        let scroll = NSScrollView()
        #else
        let window = UIWindow(frame: .zero)
        #endif

        init(_ document: RelayMarkReadingDocument, settings: RelayMarkReadingSettings = .init(), size: CGSize,
             insets: RelayMarkReadingInsets = .zero, before: (RelayMarkReadingPosition) -> Void = { _ in }) {
            before(position)
            text.insets = insets
            #if os(macOS)
            window.isReleasedWhenClosed = false
            // Pictures are compared as dark on light, whatever the system shows.
            window.appearance = NSAppearance(named: .aqua)
            scroll.documentView = text
            window.contentView = scroll
            #else
            window.overrideUserInterfaceStyle = .light
            window.addSubview(text)
            window.isHidden = false
            #endif
            text.position = position
            text.show(document, RelayMarkReadingStyle(settings: settings), images: nil)
            resize(size)
        }

        func resize(_ size: CGSize) {
            #if os(macOS)
            window.setContentSize(size)
            scroll.frame.size = size
            scroll.tile()
            text.setFrameSize(NSSize(width: scroll.contentView.bounds.width, height: text.frame.height))
            scroll.layoutSubtreeIfNeeded()
            #else
            window.frame.size = size
            text.frame = CGRect(origin: .zero, size: size)
            text.layoutIfNeeded()
            #endif
        }

        /// Lets the layout that AppKit and UIKit put off until later happen.
        func settle() {
            for _ in 0..<4 {
                #if os(macOS)
                scroll.layoutSubtreeIfNeeded()
                text.needsLayout = true
                window.displayIfNeeded()
                #else
                text.setNeedsLayout()
                text.layoutIfNeeded()
                #endif
                CATransaction.flush()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
        }

        #if os(macOS)
        /// The parts of the page, in strips of two lines or so, whose pixels show no text.
        func blankStrips() throws -> [Int] {
            let size = scroll.bounds.size, height = 50
            let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(origin: .zero, size: size))
            try #require(scroll.layer).render(in: context)
            let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            return (0..<Int(size.height) / height).filter { strip in
                !(strip * height..<(strip + 1) * height).contains { y in
                    (0..<Int(size.width) - 20).contains { pixels[y * context.bytesPerRow + $0] < 128 }
                }
            }
        }
        #endif

        /// The characters of the line at the top.
        func topLine() throws -> NSRange {
            try #require(text.reading.line(below: text.visibleTop - text.containerOrigin.y, in: text.readingManager))
        }

        func attribute(_ key: NSAttributedString.Key, of words: String) throws -> Any? {
            let range = (text.readingStorage.string as NSString).range(of: words)
            try #require(range.location != NSNotFound, "\(words)")
            return text.readingStorage.attribute(key, at: range.location, effectiveRange: nil)
        }
    }

    // Bug caught: verses found by searching for their numbers, or an offset that
    // counts the note's letter or the em spaces differently, so "go to verse 17"
    // lands in the middle of verse 16.
    @Test func everyPassageShowsItsOwnWords() throws {
        for (name, words) in [("psalm", ["PSA.23": ["Psalm 23"], "PSA.23.3": ["3\u{A0}He restoreth my soul:", "he leadeth me in the paths of righteousness\n\u{2003}\u{2003}for his name’s sake."]]),
                              ("gospel chapter", ["JHN.3": ["John 3"], "JHN.3.23": ["23\u{A0}And John also was baptizing in Ænon near to Salim, because there was much water there: and they came, and were baptized."]])] {
            let shown = Shown(try Self.document(name), size: CGSize(width: 390, height: 600))
            let text = shown.text.readingStorage.string as NSString
            for (passage, expected) in words {
                #expect(shown.text.reading.ranges(of: .passage(passage)).map { text.substring(with: $0) } == expected)
            }
        }
    }

    // Bug caught: a wrapped poetic line starting at the margin, where it reads as a new line of the poem.
    @Test func aWrappedPoeticLineHangsDeeperThanItsOwnStep() throws {
        let shown = Shown(try Self.document("psalm"), size: CGSize(width: 220, height: 900))
        let storage = shown.text.readingStorage, text = storage.string as NSString
        let geometry = try #require(RelayTextKitRanges(shown.text.textLayoutManager))
        geometry.manager.ensureLayout(for: geometry.content.documentRange)
        func lines(_ words: String) -> [CGRect] {
            geometry.segmentFrames(text.range(of: words)).filter { $0.width > 0 }
        }
        let first = lines("he leadeth me in the paths of righteousness"), second = lines("for his name’s sake.")
        #expect(first.count > 1)
        let step = first[0].minX
        #expect(step > 0)
        #expect(first.dropFirst().allSatisfy { $0.minX > step * 2 })
        #expect(abs(second[0].minX - step * 2) < 1)
        // Prose is untouched: the gospel's wrapped lines return to the margin.
        let gospel = Shown(try Self.document("gospel chapter"), size: CGSize(width: 220, height: 900))
        let style = try gospel.attribute(.paragraphStyle, of: "After these things") as? NSParagraphStyle
        #expect(style?.headIndent == 0)
    }

    // Bug caught: small capitals faked by changing the letters, which breaks
    // search and anchors; and red letters that only colour can tell apart.
    @Test func smallCapitalsAndRedLettersAreStyleOnTheSameWords() throws {
        let psalm = Shown(try Self.document("psalm"), size: CGSize(width: 390, height: 600))
        let font = try #require(try psalm.attribute(.font, of: "Lord") as? PlatformFont)
        let plain = try #require(try psalm.attribute(.font, of: "is my shepherd") as? PlatformFont)
        #expect(font.fontDescriptor.object(forKey: .featureSettings) != nil)
        #expect(plain.fontDescriptor.object(forKey: .featureSettings) == nil)
        let gospel = Shown(try Self.document("gospel chapter"), settings: .init(palette: .sepia), size: CGSize(width: 390, height: 600))
        #expect(try gospel.attribute(.foregroundColor, of: "For God so loved") as? PlatformColor != gospel.attribute(.foregroundColor, of: "After these") as? PlatformColor)
        #if os(macOS)
        let speech = NSAttributedString.Key.accessibilityCustomText
        #else
        let speech = NSAttributedString.Key.accessibilityTextCustom
        #endif
        #expect(try gospel.attribute(speech, of: "For God so loved") != nil)
        #expect(try gospel.attribute(speech, of: "After these") == nil)
    }

    // Bug caught: the text keeping the system's colour on a sepia or night page, unreadable in the other appearance.
    @Test func theChosenPaletteColoursTheText() throws {
        let night = Shown(try Self.document("psalm"), settings: .init(palette: .night), size: CGSize(width: 390, height: 600))
        let color = try #require(try night.attribute(.foregroundColor, of: "is my shepherd") as? PlatformColor)
        #expect(resolved(color, dark: false) == 0xEDF0F5)
        #expect(resolved(color, dark: true) == 0xEDF0F5)
        let sepia = Shown(try Self.document("psalm"), settings: .init(palette: .sepia), size: CGSize(width: 390, height: 600))
        let brown = try #require(try sepia.attribute(.foregroundColor, of: "is my shepherd") as? PlatformColor)
        #expect(resolved(brown, dark: false) == 0x382616)
        #expect(resolved(brown, dark: true) == 0xF2E0B8)
    }

    // Bug caught: a colour changed on one platform only, or one too faint to read on its page.
    @Test func palettesMatchTheSpecAndAreReadable() throws {
        struct File: Decodable { let palettes: [String: [String: [String: String]]] }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: Self.spec.appendingPathComponent("palettes-v1.json")))
        #expect(Set(file.palettes.keys) == Set(RelayMarkReadingSettings.Palette.allCases.map(\.rawValue)))
        func hex(_ value: String?) -> UInt32? { value.flatMap { UInt32($0.dropFirst(), radix: 16) } }
        func luminance(_ hex: UInt32) -> Double {
            zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { sum, part in
                let value = Double((hex >> part.0) & 0xFF) / 255
                return sum + part.1 * (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4))
            }
        }
        for palette in RelayMarkReadingSettings.Palette.allCases {
            let ours = palette.shades
            for (name, shades) in [("light", ours.light), ("dark", ours.dark)] {
                let spec = try #require(file.palettes[palette.rawValue]?[name])
                #expect(shades == .init(background: hex(spec["background"]), text: hex(spec["text"]), secondary: hex(spec["secondary"]),
                                        link: hex(spec["link"]), redLetter: try #require(hex(spec["red_letter"]))), "\(palette) \(name)")
                let page = shades.background ?? (name == "light" ? 0xFFFFFF : 0x1E1E1E)
                for ink in [shades.text, shades.secondary, shades.link, shades.redLetter].compactMap({ $0 }) {
                    let (low, high) = (min(luminance(ink), luminance(page)), max(luminance(ink), luminance(page)))
                    #expect((high + 0.05) / (low + 0.05) >= 4.5, "\(palette) \(name) \(String(ink, radix: 16))")
                }
            }
        }
    }

    // Bug caught: a preference written by a newer version throwing away every other choice.
    @Test func anUnknownSettingKeepsTheOthers() throws {
        let stored = Data(#"{"textSize":"large","typeface":"blackletter","palette":"night"}"#.utf8)
        #expect(try JSONDecoder().decode(RelayMarkReadingSettings.self, from: stored) == .init(textSize: .large, palette: .night))
    }

    @Test func settingsChangeTheSizeFaceAndSpacing() throws {
        let document = try Self.document("gospel chapter")
        func shown(_ settings: RelayMarkReadingSettings) throws -> (font: PlatformFont, style: NSParagraphStyle) {
            let view = Shown(document, settings: settings, size: CGSize(width: 390, height: 600))
            return (try #require(try view.attribute(.font, of: "After these") as? PlatformFont),
                    try #require(try view.attribute(.paragraphStyle, of: "After these") as? NSParagraphStyle))
        }
        let standard = try shown(.init()), changed = try shown(.init(textSize: .extraLarge, typeface: .sansSerif, lineSpacing: .relaxed))
        #expect(abs(changed.font.pointSize / standard.font.pointSize - 1.3) < 0.05)
        #expect(changed.font.familyName != standard.font.familyName)
        #expect(changed.style.lineSpacing > standard.style.lineSpacing)
    }

    // Bug caught: scrolling to an estimated height, so the verse is above or
    // below the top; and the reader being told another verse is there.
    @Test func goingToAPassagePutsItAtTheTopAndReportsIt() throws {
        let shown = Shown(try Self.document("gospel chapter"), size: CGSize(width: 260, height: 160), insets: .init(top: 30, horizontal: 10, bottom: 400))
        #expect(shown.position.top?.name == "JHN.3")
        for verse in ["JHN.3.22", "JHN.3.17", "JHN.3.23", "JHN.3.16"] {
            shown.position.scroll(to: verse)
            #expect(shown.position.top?.name == verse)
            let line = try #require(shown.position.frames(of: verse).first)
            #expect(abs(line.minY - shown.text.visibleTop) < 2, "\(verse)")
        }
    }

    // Bug caught: a link that opens the app at a verse being lost because the text was not laid out yet.
    @Test func aPlaceAskedForBeforeTheViewAppearsIsKept() throws {
        let shown = Shown(try Self.document("gospel chapter"), size: CGSize(width: 260, height: 160), insets: .init(top: 0, horizontal: 0, bottom: 400)) {
            $0.scroll(to: "JHN.3.22")
        }
        #expect(shown.position.top?.name == "JHN.3.22")
    }

    // Bug caught: unfolding a phone or choosing larger text losing the reader's place.
    @Test func resizingAndNewSettingsKeepThePlace() throws {
        let document = try Self.document("gospel chapter")
        let shown = Shown(document, size: CGSize(width: 260, height: 160), insets: .init(top: 20, horizontal: 10, bottom: 600))
        shown.position.scroll(to: "JHN.3.17")
        shown.resize(CGSize(width: 520, height: 160))
        #expect(shown.position.top?.name == "JHN.3.17")
        shown.text.show(document, RelayMarkReadingStyle(settings: .init(textSize: .extraLarge)), images: nil)
        shown.resize(CGSize(width: 520, height: 161))
        #expect(shown.position.top?.name == "JHN.3.17")
        #expect(abs(try #require(shown.position.frames(of: "JHN.3.17").first).minY - shown.text.visibleTop) < 2)
    }

    /// A book: chapters of verses whose paragraphs differ in length, so TextKit's estimates of what it has not laid out are wrong.
    static func book(chapters: Int, from first: Int = 1) throws -> RelayMarkReadingDocument {
        var blocks: [[String: Any]] = [], annotations: [[String: Any]] = []
        func id(_ number: Int) -> String { "b0000000000004000a" + String(format: "%015x", number) }
        func passage(_ block: String, _ start: Int, _ quote: String, _ name: String) {
            annotations.append(["id": "p\(annotations.count)", "type": "passage",
                "anchor": ["block_id": block, "start": start, "end": start + quote.utf16.count, "quote": quote], "props": ["name": name, "label": name]])
        }
        for chapter in first..<first + chapters {
            let heading = id(chapter * 100), title = "Chapter \(chapter)"
            blocks.append(["id": heading, "type": "heading", "props": ["level": 1, "headingId": NSNull()], "content": [["type": "text", "text": title]]])
            passage(heading, 0, title, "B.\(chapter)")
            var verse = 1
            while verse <= 30 {
                let block = id(chapter * 100 + verse)
                var text = ""
                for _ in 0..<(1 + (chapter * 7 + verse) % 9) where verse <= 30 {
                    let words = "\(verse)\u{A0}" + Array(repeating: "and he went out from thence", count: 1 + (chapter * 5 + verse * 3) % 8).joined(separator: ", ") + "."
                    if !text.isEmpty { text += " " }
                    passage(block, text.utf16.count, words, "B.\(chapter).\(verse)")
                    text += words
                    verse += 1
                }
                blocks.append(["id": block, "type": "paragraph", "content": [["type": "text", "text": text]]])
            }
        }
        return try RelayMarkReadingDocument(JSONSerialization.data(withJSONObject: ["type": "relaymark.document", "blocks": blocks, "annotations": annotations]),
                                            source: .edition(id: "book", revision: "1"))
    }

    // Bug caught: TextKit correcting its estimate of unseen text after the view
    // was resized, reported as the reader's own scrolling, so unfolding a phone
    // turned Genesis 24:5 into 23:5.
    @Test(arguments: ["B.2.5", "B.24.5", "B.50.28"]) func aBookKeepsItsPlaceWhenItIsLaidOutAgain(verse: String) throws {
        let document = try Self.book(chapters: 50)
        let narrow = CGSize(width: 420, height: 700), wide = CGSize(width: 860, height: 640)
        let shown = Shown(document, size: narrow, insets: .init(top: 20, horizontal: 20, bottom: 700))
        shown.position.scroll(to: verse)
        shown.settle()
        func expectPlace(_ change: String) throws {
            shown.settle()
            #expect(shown.position.top?.name == verse, "\(change)")
            #expect(abs(try #require(shown.position.frames(of: verse).first).minY - shown.text.visibleTop) < 2, "\(change)")
        }
        try expectPlace("arriving")
        for round in 1...2 {
            shown.resize(wide)
            try expectPlace("unfolding \(round)")
            shown.resize(narrow)
            try expectPlace("folding \(round)")
        }
        for size in [RelayMarkReadingSettings.TextSize.extraLarge, .standard] {
            shown.text.show(document, RelayMarkReadingStyle(settings: .init(textSize: size)), images: nil)
            try expectPlace("text size \(size)")
        }
        shown.text.maximumLineWidth = 240
        try expectPlace("line width")
    }

    // Bug caught: each new width taking the start of the line it restored for the
    // reader's place, so folding and unfolding a phone, or dragging a window's
    // edge, crept back through the book.
    @Test func changingTheWidthAgainAndAgainDoesNotMoveThePlace() throws {
        let shown = Shown(try Self.book(chapters: 30), size: CGSize(width: 420, height: 700), insets: .init(top: 20, horizontal: 20, bottom: 700))
        shown.position.scroll(to: "B.24.5")
        shown.settle()
        // The reader scrolls on into the verse, to a line no verse starts in.
        let line = try #require(shown.position.frames(of: "B.24.5").dropLast().last)
        shown.text.scroll(top: line.minY, animated: false)
        shown.settle()
        let place = try shown.topLine()
        #expect(NSLocationInRange(place.location, shown.text.reading.ranges(of: .passage("B.24.5"))[0]))
        for round in 1...4 {
            for width in [530.0, 860, 610, 420] {
                shown.resize(CGSize(width: width, height: 700))
                shown.settle()
                #expect(NSLocationInRange(place.location, try shown.topLine()), "round \(round), \(width) wide")
            }
            #expect(try shown.topLine() == place, "round \(round)")
        }
        // The place follows the reader again from where they scroll to.
        shown.position.scroll(to: "B.3.4")
        shown.resize(CGSize(width: 860, height: 700))
        shown.settle()
        #expect(shown.position.top?.name == "B.3.4")
    }

    // Bug caught: text that came or went above the reader putting the line at the
    // top flush with the page, so the words they were reading jumped by up to a line.
    @Test(arguments: [0.0, 5, 11, 17, 23]) func textThatChangesAboveLeavesTheWordsWhereTheyWere(past: CGFloat) throws {
        let shown = Shown(try Self.book(chapters: 6), size: CGSize(width: 390, height: 700), insets: .init(top: 20, horizontal: 20, bottom: 700))
        shown.position.scroll(to: "B.4.6")
        shown.settle()
        shown.text.scroll(top: shown.text.visibleTop + past, animated: false)
        shown.settle()
        func words() throws -> CGFloat { try #require(shown.position.frames(of: "B.4.7").first).minY - shown.text.visibleTop }
        let before = try words(), style = RelayMarkReadingStyle(settings: .init())
        for (first, count) in [(3, 4), (4, 3), (1, 6), (4, 1), (2, 5)] {
            shown.text.show(try Self.book(chapters: count, from: first), style, images: nil)
            shown.settle()
            #expect(abs(try words() - before) < 1, "chapters from \(first)")
        }
        // More room after the text is no reason to move it either.
        shown.text.insets.bottom = 300
        shown.settle()
        #expect(abs(try words() - before) < 1)
        // Lines break elsewhere at another size, so one starts the page.
        shown.text.show(try Self.book(chapters: 5, from: 2), RelayMarkReadingStyle(settings: .init(textSize: .large)), images: nil)
        shown.settle()
        #expect(shown.position.top?.name == "B.4.6")
        #expect(abs(try #require(shown.text.frames([shown.topLine()]).first).minY - shown.text.visibleTop) < 1)
    }

    // Bug caught: a chapter loaded before the first one appearing in its place.
    @Test func textThatArrivesBeforeTheStartLeavesTheWordsThere() throws {
        let shown = Shown(try Self.book(chapters: 2, from: 4), size: CGSize(width: 390, height: 700), insets: .init(top: 20, horizontal: 20, bottom: 700))
        shown.settle()
        func words() throws -> CGFloat { try #require(shown.position.frames(of: "B.4.2").first).minY - shown.text.visibleTop }
        let before = try words()
        shown.text.show(try Self.book(chapters: 3, from: 3), RelayMarkReadingStyle(settings: .init()), images: nil)
        shown.settle()
        #expect(abs(try words() - before) < 1)
        // Nothing came before it: the start keeps the space above it.
        let start = Shown(try Self.book(chapters: 2), size: CGSize(width: 390, height: 700))
        start.text.show(try Self.book(chapters: 2), RelayMarkReadingStyle(settings: .init(textSize: .large)), images: nil)
        start.text.insets.top = 20
        start.settle()
        #expect(start.text.visibleTop == 0)
    }

    #if os(iOS)
    // Bug caught: UIKit putting its own scroll position back when an animated
    // resize ends, so turning a phone to landscape and back moved Genesis 24:7 to
    // 24:5. Only the text is resized here: animating the test's window hides it.
    @Test func turningThePhoneKeepsThePlace() async throws {
        let shown = Shown(try Self.book(chapters: 30), size: CGSize(width: 420, height: 800), insets: .init(top: 0, horizontal: 20, bottom: 700))
        shown.position.scroll(to: "B.24.5")
        shown.settle()
        for size in [CGSize(width: 800, height: 420), CGSize(width: 420, height: 800)] {
            await withCheckedContinuation { done in
                UIView.animate(withDuration: 0.2) {
                    shown.text.frame.size = size
                    shown.text.layoutIfNeeded()
                } completion: { _ in done.resume() }
            }
            shown.settle()
            #expect(shown.position.top?.name == "B.24.5", "\(size)")
            #expect(abs(try #require(shown.position.frames(of: "B.24.5").first).minY - shown.text.visibleTop) < 2, "\(size)")
        }
    }
    #endif

    #if os(iOS)
    // Bug caught: unfolding a phone after its keyboard had been up. UIKit then
    // announces the keyboard again, and text with the focus scrolled to its
    // selection: the start of the book, when the last tap only put the keyboard away.
    @Test(arguments: [NSRange(location: 0, length: 0), NSRange(location: 3000, length: 20)])
    func aKeyboardElsewhereDoesNotScrollTheText(to selection: NSRange) throws {
        let shown = Shown(try Self.book(chapters: 6), size: CGSize(width: 420, height: 800))
        shown.window.makeKeyAndVisible()
        shown.position.scroll(to: "B.4.6")
        shown.settle()
        try #require(shown.text.becomeFirstResponder())
        shown.text.selectedRange = selection
        let keyboard = CGRect(x: 0, y: 800, width: 420, height: 0)
        NotificationCenter.default.post(name: UIResponder.keyboardDidShowNotification, object: shown.window.screen, userInfo: [
            UIResponder.keyboardFrameBeginUserInfoKey: keyboard, UIResponder.keyboardFrameEndUserInfoKey: keyboard,
            UIResponder.keyboardAnimationDurationUserInfoKey: 0.0, UIResponder.keyboardIsLocalUserInfoKey: true])
        // Nothing moves an animation on in a test's window.
        #expect(!shown.text.isScrollAnimating)
        #expect(shown.position.top?.name == "B.4.6")
    }
    #endif

    #if os(iOS)
    // Bug caught: turning a device at the end of a book. The safe area changes
    // before the text's width, UIKit moves the last page for it, and the view took
    // that for the reader scrolling back by some verses.
    @Test func aChangedSafeAreaKeepsThePlace() throws {
        let shown = Shown(try Self.book(chapters: 50), size: CGSize(width: 420, height: 700))
        func margins(bottom: CGFloat, top: CGFloat = 0) {
            shown.text.contentInset = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        }
        shown.position.scroll(to: "B.50.30")
        shown.settle()
        let verse = try #require(shown.position.top?.name)
        for bottom in [200.0, 25, 34] {
            margins(bottom: bottom)
            shown.resize(CGSize(width: 860, height: 700))
            shown.settle()
            margins(bottom: 0)
            shown.resize(CGSize(width: 420, height: 700))
            shown.settle()
            #expect(shown.position.top?.name == verse, "\(bottom)")
        }
        // A bar over the text moves neither the text nor the place.
        shown.position.scroll(to: "B.24.5")
        shown.settle()
        let offset = shown.text.contentOffset.y
        margins(bottom: 0, top: 44)
        shown.settle()
        #expect(shown.text.contentOffset.y == offset)
        margins(bottom: 0)
        shown.settle()
        #expect(shown.text.contentOffset.y == offset)
        #expect(shown.position.top?.name == "B.24.5")
    }
    #endif

    // Bug caught: the last verse measured where TextKit had guessed it, so going
    // to it opened chapter 35; and a height that lagged behind the text stopping
    // the last page's scroll in chapter 34.
    @Test func theLastPageOfABookIsReachedAndKept() throws {
        let shown = Shown(try Self.book(chapters: 50), size: CGSize(width: 420, height: 700))
        shown.position.scroll(to: "B.50.30")
        shown.settle()
        #expect(try #require(shown.position.frames(of: "B.50.30").last).maxY <= shown.text.visibleTop + 700)
        // A wider page ends higher up, so an earlier verse is at its top; the reader's own verse stays in sight and comes back.
        let verse = try #require(shown.position.top?.name)
        #expect(verse.hasPrefix("B.50."))
        for width in [860.0, 420, 860, 420] {
            shown.resize(CGSize(width: width, height: 700))
            shown.settle()
            let lines = shown.position.frames(of: verse), top = shown.text.visibleTop
            #expect(try #require(lines.first).minY < top + 700 && #require(lines.last).maxY > top, "\(width)")
        }
        #expect(shown.position.top?.name == verse)
    }

    // Bug caught: a second, private idea of where a verse is, that marks and comments could not share.
    @Test func aPassageAndItsAnchorAreTheSamePlace() throws {
        let document = try Self.document("psalm")
        let verse = try #require(document.passage(named: "PSA.23.2"))
        let anchor = try document.anchor(for: verse)
        let shown = Shown(document, size: CGSize(width: 260, height: 120), insets: .init(top: 0, horizontal: 0, bottom: 400))
        #expect(shown.text.reading.ranges(of: .anchor(anchor)) == shown.text.reading.ranges(of: .passage("PSA.23.2")))
        shown.position.scroll(to: anchor)
        #expect(shown.position.top?.name == "PSA.23.2")
        // Another revision is another text: the anchor does not guess.
        #expect(try Self.document("psalm", revision: "2").ranges(of: anchor).isEmpty)
    }

    // Bug caught: a note's caller doing nothing, and the note's own marker showing as an editor's chip.
    @Test func aNoteOpensInTheAppOrScrollsToItsWords() throws {
        let shown = Shown(try Self.document("gospel chapter"), size: CGSize(width: 260, height: 160), insets: .init(top: 0, horizontal: 0, bottom: 400))
        var opened: [String] = []
        shown.text.onLink = { link in
            if case .note(let note, let frame) = link { opened.append(note.text); #expect(!frame.isNull) }
            return true
        }
        let caller = (shown.text.readingStorage.string as NSString).range(of: "everlasting life.a")
        #expect(shown.text.follow("#fn-a", at: NSRange(location: NSMaxRange(caller) - 1, length: 1)))
        #expect(opened == ["a\u{A0}Or: one and only Son."])
        shown.text.onLink = { _ in false }
        #expect(shown.text.follow("#fn-a", at: nil))
        #expect(!shown.text.follow("#nowhere", at: nil))
        let manager = try #require(shown.text.textLayoutManager)
        manager.ensureLayout(for: manager.documentRange)
        var anchors = 0
        let marker = try #require(shown.text.reading.document?.prose.blockAtoms.first?.range.location)
        manager.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
            anchors += manager.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location) == marker ? 1 : 0
            return true
        }
        #expect(anchors == 0)
    }

    // Bug caught: VoiceOver reading a verse in halves, or in another order than the page.
    @Test func readingStopsAreEachVerseWholeInOrder() throws {
        func spoken(_ name: String) throws -> [String] {
            let shown = Shown(try Self.document(name), size: CGSize(width: 390, height: 600))
            return shown.text.reading.stops.map { shown.text.reading.speech($0.ranges, in: shown.text.readingStorage).text.string }
        }
        #expect(try spoken("psalm") == ["Psalm 23", "A Psalm of David.", "1 The Lord is my shepherd; I shall not want.",
            "2 He maketh me to lie down in green pastures: he leadeth me beside the still waters.",
            "3 He restoreth my soul: he leadeth me in the paths of righteousness for his name’s sake.",
            "Horizontal rule", "a Hebrew: waters of rest."])
        let gospel = try spoken("gospel chapter")
        #expect(gospel.count == 7)
        #expect(gospel[1].hasPrefix("16 For God so loved") && gospel[1].hasSuffix("everlasting life."))
        #expect(gospel[2].hasPrefix("17 ") && gospel[3].hasPrefix("22 ") && gospel[4].hasPrefix("23 "))
    }

    #if os(macOS)
    // Bug caught: the place put back in the middle of AppKit's layout, after it had
    // drawn the page at the old one. A resized window then stayed partly or wholly
    // blank, though the place was reported rightly and TextKit had laid out its text.
    @Test(arguments: [("B.24.5", nil), ("B.30.3", nil), ("B.24.5", "B.9.2"), ("B.9.2", "B.30.3")] as [(String, String?)])
    func aResizedWindowIsDrawnWhereItIsScrolled(from start: String, goingTo verse: String?) throws {
        let shown = Shown(try Self.book(chapters: 30), settings: .init(palette: .sepia), size: CGSize(width: 900, height: 700),
                          insets: .init(top: 20, horizontal: 20, bottom: 900))
        shown.window.appearance = NSAppearance(named: .aqua)
        shown.position.scroll(to: start)
        shown.settle()
        #expect(try shown.blankStrips().isEmpty, "before any resize")
        for width in [480.0, 700, 560, 900, 420, 820] {
            // The window's own resize only: asking for another layout, as settle() does, would draw the page again.
            shown.window.setContentSize(CGSize(width: width, height: 700))
            if let verse { shown.position.pending = (.passage(verse), false) }
            for _ in 0..<5 {
                shown.window.displayIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
            #expect(try shown.blankStrips().isEmpty, "\(width) wide")
            #expect(shown.position.top?.name == verse ?? start, "\(width) wide")
        }
    }

    // Bug caught: the public view dropping its settings, insets or position on the
    // way to the text, or a host-scrolled text cut off below its first screen.
    @Test func theSwiftUIViewShowsReportsAndMeasuresTheText() throws {
        let position = RelayMarkReadingPosition()
        position.scroll(to: "JHN.3.17")
        let host = NSHostingView(rootView: RelayMarkReadingView(try Self.document("gospel chapter"), settings: .init(palette: .night),
            position: position, insets: .init(top: 0, horizontal: 12, bottom: 400)).frame(width: 260, height: 160))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 260, height: 160), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        #expect(position.top?.name == "JHN.3.17")
        let text = try #require(position.surface as? RelayMarkReadingTextView)
        #expect(text.reading.style?.settings.palette == .night)
        #expect(text.textContainerOrigin == NSPoint(x: 12, y: 0))
        func height(_ width: CGFloat) throws -> CGFloat {
            NSHostingView(rootView: RelayMarkReadingView(try Self.document("gospel chapter"), insets: .zero, layout: .content)
                .frame(width: width)).fittingSize.height
        }
        let narrow = try height(200), wide = try height(600)
        #expect(narrow > wide * 1.5 && wide > 100)
    }

    // Bug caught: the rotor skipping a verse, or framing the paragraph instead of the verse.
    @Test func theMacRotorStepsThroughPassagesInOrder() throws {
        let shown = Shown(try Self.document("gospel chapter"), size: CGSize(width: 260, height: 700))
        let rotor = try #require(shown.text.accessibilityCustomRotors().last)
        let parameters = NSAccessibilityCustomRotor.SearchParameters()
        parameters.searchDirection = .next
        var starts: [Int] = []
        while let item = shown.text.rotor(rotor, resultFor: parameters), starts.count < 10 {
            starts.append(item.targetRange.location)
            parameters.currentItem = item
        }
        #expect(starts == ["JHN.3", "JHN.3.16", "JHN.3.17", "JHN.3.22", "JHN.3.23"].map { shown.text.reading.ranges(of: .passage($0))[0].location })
        let first = shown.text.accessibilityFrame(for: shown.text.reading.ranges(of: .passage("JHN.3.16"))[0])
        let later = shown.text.accessibilityFrame(for: shown.text.reading.ranges(of: .passage("JHN.3.22"))[0])
        // Screen coordinates rise upwards.
        #expect(first.height > 0 && later.height > 0 && first.minY > later.minY)
    }

    private func resolved(_ color: PlatformColor, dark: Bool) -> UInt32? {
        var hex: UInt32?
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            guard let rgb = color.usingColorSpace(.sRGB) else { return }
            hex = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
        }
        return hex
    }
    #else
    // Bug caught: VoiceOver's box around the paragraph instead of the verse, and a note only sight can open.
    @Test func voiceOverElementsFollowTheTextAndItsLines() throws {
        let shown = Shown(try Self.document("gospel chapter"), size: CGSize(width: 260, height: 700))
        let elements = try #require(shown.text.accessibilityElements as? [RelayMarkReadingElement])
        #expect(!shown.text.isAccessibilityElement)
        #expect(elements.compactMap(\.accessibilityIdentifier) == ["JHN.3", "JHN.3.16", "JHN.3.17", "JHN.3.22", "JHN.3.23"])
        #expect(elements[0].accessibilityTraits.contains(.header))
        #expect(elements[1].accessibilityCustomActions?.map(\.name) == ["Note a"])
        let frames = elements.map(\.accessibilityFrameInContainerSpace)
        #expect(frames.allSatisfy { $0.height > 0 })
        #expect(zip(frames, frames.dropFirst()).allSatisfy { $0.minY <= $1.minY && $0.maxY <= $1.maxY })
        #expect(frames[1].union(frames[2]).height > frames[1].height)
    }

    private func resolved(_ color: PlatformColor, dark: Bool) -> UInt32? {
        let shown = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        var parts = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        guard shown.getRed(&parts.0, green: &parts.1, blue: &parts.2, alpha: &parts.3) else { return nil }
        return [parts.0, parts.1, parts.2].reduce(0) { $0 << 8 | UInt32(($1 * 255).rounded()) }
    }
    #endif
}
