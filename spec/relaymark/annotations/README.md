# Anchors, ink and comments

A person can mark something they read: highlight a phrase, circle a word, draw
in the margin, or comment on a sentence. The mark appears on what it marks. It
never becomes part of the text, and the text keeps one reading order.

This document defines what a mark is attached to (its **anchor**), where that is
after the text changes, where the mark reads, and what a drawing carries. Ink
and comments use the same anchor. A comment's words belong to the host's
conversation system; only its anchor is defined here.

| File | Holds |
| --- | --- |
| [`relaymark-anchor.schema.json`](../schemas/relaymark-anchor.schema.json) | An anchor |
| [`relaymark-annotation.schema.json`](../schemas/relaymark-annotation.schema.json) | An ink mark |
| [`anchors-v1.json`](anchors-v1.json) | Capture, resolution, reading order and drawing placement, by job |
| [`anchors-yjs-v1.json`](anchors-yjs-v1.json) | The same resolution over real Yjs edits by one and two people |
| [`schemas-v1.json`](schemas-v1.json) | What the schemas accept and refuse |
| [`layer-order-v1.json`](layer-order-v1.json) | The order of layer blocks around one block |

## Where a mark lives

A mark is its author's own record, held by the host beside the document.

- A mark MUST NOT be written into the document: not as a block, an inline mark,
  an entry in `annotations`, or any other shared document state. Everyone who
  reads the document would receive it.
- A mark carries no owner, audience or grant. The host decides who may read it.
  Sharing the document never shares a mark.
- An anchor quotes its source. A host MUST protect the anchor exactly as it
  protects the mark, and MUST NOT give a quote to someone who may not read the
  source it came from, even when they may read the mark.
- Marking something needs permission to read it, never to edit it.
- Diagnostics, logs, counts and previews MUST NOT reveal a mark, or its quote,
  to anyone who may not read the mark.

The document's own `annotations` list remains for facts about the shared text
that every reader may see, such as `source_grounding` and `redaction`. The
personal types `comment`, `private_note` and `highlight` are gone from it.

## The anchor

`source` names the text the anchor was made in.

- `document`: a living document, with the incarnation, schema and Yjs root its
  relative positions belong to.
- `edition`: one immutable published text and its revision. Any change to the
  text is another revision. Its block ids are the publisher's stable passage
  ids.

`target` is one of:

- `text`: a range that starts and ends in a text block. It holds the block ids
  and offsets at capture, the quoted words, and for a document the Yjs range.
- `block`: a whole block, whatever it comes to say.
- `region`: a rectangle in an image block or one page of a file, as fractions
  of its upright width and height from the top left. This is the W3C Media
  Fragments `xywh=percent:` rectangle with each number divided by 100. `content`
  is the host's identity of the exact image, so a replaced image is noticed.

An anchor MUST NOT hold page, screen or scroll coordinates.

### Text and offsets

`anchor_blocks` lists every identified block of a document in reading order.
A paragraph, heading, code block or other block of inline content has `text`;
any other block has `null`. In `text`, a hard break is `U+000A` and any other
inline object is one `U+FFFC`. Offsets count UTF-16 code units, so an offset is
the ProseMirror parent offset, a JavaScript string index and an `NSRange`
location. Text is compared exactly. No runtime normalizes it.

A range over several blocks joins their text with `U+000A` and skips blocks
without text. An empty end in a neighbouring block is not part of the range.

### Three kinds of evidence

A text target keeps three selectors, all standard:

1. The [Yjs relative positions](https://docs.yjs.dev/api/relative-positions)
   follow the words through concurrent edits. The start MUST be created with
   association `0` and the end with association `-1`, so text typed at either
   edge stays outside. `range.anchor` is always the start. The bytes are those
   of the [portable relative range](../collaboration/README.md#portable-relative-ranges).
2. The block ids and offsets are a W3C
   [TextPositionSelector](https://www.w3.org/TR/annotation-model/#text-position-selector)
   inside each block.
3. The quote is a W3C
   [TextQuoteSelector](https://www.w3.org/TR/annotation-model/#text-quote-selector):
   the exact words and up to 32 units on each side, inside their own blocks. A
   context never splits a surrogate pair. The quote is at most 8,192 units;
   anchor blocks for more.

A Yjs position says where the words were. Only the quote says they are still the
same words. Both are needed: after an edit, a position on *Jane* can resolve
perfectly well to *June*.

## Resolving an anchor

The host resolves the Yjs range in the current replica and passes the two places
to `resolve_anchor` with the current source and blocks. Every surface uses the
answer's `state`.

| State | Meaning | Show |
| --- | --- | --- |
| `attached` | The same words, block or image | The mark in place |
| `changed` | The place is known, but its words or image are not the marked ones | The mark, whole, beside its block, and say the text changed |
| `detached` | No place | The mark beside `block_id` when a block survives, else in its author's unattached marks |

The rules, in order:

1. **Another source.** A different incarnation, edition revision or document is
   `detached` with `source_changed`. Yjs positions from another incarnation are
   never used.
2. **A place.** When both positions resolve to a non-empty range, the anchor is
   `attached` if the range holds exactly the quoted words and still starts and
   ends at a word edge where it did before. Otherwise it is `changed`. The edge
   rule catches *Jane* becoming *Janet* and an accent or skin tone added to the
   last character. Scripts written without spaces are exempt, because
   neighbouring letters there say nothing about one word.
3. **The words left their place**, as when a block is moved, or a deletion is
   undone. The anchor is `attached` again only where the exact words stand
   between exactly the same neighbours: once in the original block, or, when the
   quote and its context are at least 32 units, once in the whole document.
4. **Nothing.** The anchor is `detached` with `text_missing` or `block_missing`.

A `suggestion` is one place the same words stand now. The host MAY offer it to
the author. It MUST NOT apply it. With several equal candidates there is none.

A host MUST keep a mark it cannot place. When its author reconnects it, capture
a new anchor for the same mark.

| Edit | State |
| --- | --- |
| Insert before, or at either edge | `attached` |
| Format the words | `attached` |
| Insert inside, replace a letter, delete part, extend the word | `changed` |
| Delete all the words | `detached`, beside the block |
| Delete the block | `detached`, unattached |
| Move the block, keeping its id | `attached` |
| Split the block just before the words | `detached`, with a suggestion |

Splitting a block near a mark detaches it because the editor deletes the words
and inserts them in a new block with new neighbours. That is deliberate:
certainty is not available, and a wrong guess is worse than a question.

## Reading order and accessibility

A mark reads directly after the block it belongs to, never inside the text.
`order_annotations` gives the one order: by block, then attached and changed
marks before detached ones, then by where the mark starts, then `order`, then
`id` by UTF-16 code units. Marks without a block come last, apart from the text.

Every surface MUST expose each mark it shows to assistive technology in that
order, with its kind, its state when not attached, the quoted words, and its
`description` when it has one: "Drawing on Jane. A circle around the name."
Reaching and leaving a mark MUST NOT move the reader's place in the text. A mark
drawn over text MUST NOT hide the text from assistive technology, selection or
search.

Export and print follow the same order. A host includes marks only when their
author asks for them.

## Ink

`relaymark.annotation` is one mark: everything a person drew or marked as one
gesture of meaning, with one anchor.

- `highlight`, `underline` and `strikethrough` have no drawing. They are painted
  from the current text layout, so they follow the words across lines, sizes and
  screens. A text mark is shown only while it is `attached`; otherwise show a cue
  beside the block.
- `drawing` keeps what the person drew. A drawing that is part of the writing
  itself is not a mark: it is an image block in the document.

Recognizing a gesture as a highlight or underline MUST keep the original drawing
until the person agrees.

### Drawing geometry

Stroke coordinates are in the layout units (points or CSS pixels) at capture,
measured from the top left of the target, x to the right and y down. `captured`
records the target's layout then:

- `basis: "text"`: `size` is the target's font size, and `lines` are its line
  fragments. For a `block` target of text, these are the block's lines.
- `basis: "box"`: `size` is the shown width of the image or page, and `lines`
  holds its one rectangle.

Each device reads the current layout from its own text system, such as
`Range.getClientRects()` or TextKit line fragments. RelayMark lays out no text.
`place_drawing` answers `scale`, the current `size` over the captured one, and:

- `over` when the anchor is `attached`, the target has the same number of lines,
  and each scaled line is within half the font size of the current one (2% of the
  width for a box);
- `beside` otherwise: show the whole drawing after the block or on request.

A drawing scales evenly and as a whole. It MUST NOT be stretched, split between
lines or redrawn to fit.

### Drawing data

`original` names the bytes the drawing was saved as: media type, SHA-256 digest
and length. The host stores them as a protected file. `preview` is an optional
PNG of the strokes alone. It MUST NOT include the text or image underneath,
because it could then be shared without its source.

**No drawing format is admitted yet.** A host MUST NOT store shared drawings
until this section names one. A format qualifies when a stroke survives a round
trip with its id, tool, color, transform, and each point's position, time, force,
tilt, direction, size and opacity; when a browser can show it; and when a
maintained, suitably licensed reader exists beyond one platform. The candidates
are [W3C InkML](https://www.w3.org/TR/InkML/), the
[Universal Ink Model](https://developer-docs.wacom.com/docs/overview/specifications/universal-ink-model/)
and PencilKit's own
[drawing data](https://developer.apple.com/documentation/pencilkit/pkdrawing-swift.struct).
A new encoding is considered only if all three fail, with the failures recorded.

Whatever the format, a device that cannot read `original` shows `preview`, and a
device that cannot write every property it read MUST NOT save over it.

## Conformance

Every case names an engine job. The JavaScript reference (`src/anchors.js`),
relaymark-core (`anchors.rs`), Swift (`RelayMarkAnchor`) and Elixir
(`RelayMark.Anchor`) run the same files. JavaScript and Swift also run the Yjs
cases, applying the updates in both orders. The Elixir adapter holds no Yjs, so
its host passes positions or resolves without them.

```sh
npm run conformance
node --test test/anchors-yjs.test.js
cargo test -p relaymark-core --test conformance
(cd adapters/elixir && mix test test/relay_mark_anchor_test.exs)
swift test --filter Anchor
node scripts/anchors-yjs-fixture.mjs   # regenerate the Yjs updates
```
