# Long-form and reference text

Scripture, legislation, plays and annotated editions need more than ordinary
prose: numbered passages, verse lines, notes, small capitals and red-letter
words. This document says how a RelayMark document carries each one, so every
renderer shows the same text and names the same places. Most use what RelayMark
already has.

| File | Holds |
| --- | --- |
| [`long-form-v1.json`](long-form-v1.json) | A psalm, a gospel chapter and numbered clauses, with their passages and notes, by job |
| [`palettes-v1.json`](palettes-v1.json) | The reading palettes' colours |
| [`reading-marks.json`](../collaboration/fixtures/reading-marks.json) | The two inline marks in every form |

## Passages

A passage is a named place a reader can go to: a verse, a clause, a chapter
heading. It is a fact about the shared text, so it is an entry in the document's
`annotations`:

```json
{"id": "p3", "type": "passage",
 "anchor": {"block_id": "b…", "start": 40, "end": 75, "quote": "3 He restoreth my soul:"},
 "props": {"name": "PSA.23.3", "label": "3"}}
```

- `props.name` is the host's own stable name. RelayMark gives it no meaning.
  `props.label` is what a person calls it, and is optional.
- Offsets are UTF-16 units in the block's text, exactly as in an
  [anchor](../annotations/README.md): a hard break is one unit and an inline
  object is one unit. Without offsets the passage is the whole block.
- Several entries with one name are one passage, in reading order. A verse that
  runs into the next stanza is two entries.
- An entry whose `quote` is not the text at its offsets is left out. It is never
  moved to a guess. A document whose text changes is published with new entries.
- Passages may be a chapter's heading and its verses side by side. The visible
  verse number is text and MAY be absent; a passage never depends on it.

`reading_outline` lists the passages and notes of a document. A mark or comment
on a passage uses the one anchor contract: the first range's start and the last
range's end are the `start` and `end` that `capture_anchor` takes. There is no
second kind of anchor.

A document's `annotations` are not part of its collaborative body. An edition
carries them. A living document that converts to a snapshot loses them.

## Verse numbers

A verse number is ordinary text in a `superscript` mark, followed by a no-break
space (U+00A0) so it never ends a line.

## Poetry

A stanza is a paragraph and a line is a `hard_break`. A poetic line begins with
one or more em spaces (U+2003), one for each step in from the margin. Pandoc's
line blocks keep leading spaces in the same way.

A renderer MUST keep the em spaces. It SHOULD hang the rest of a long line two
ems deeper than the line's own step, so a wrapped line is never mistaken for a
new one. A renderer that does nothing still shows every line and step.

## Notes

A note's caller is a link to a fragment around a `superscript`:
`[<sup>a</sup>](#fn-a)`. The note is the blocks that follow the
`relay.paper_control` anchor of the same name, up to the next anchor, heading or
rule. A reader MAY show the note where the caller is instead of moving to it. The
anchor itself shows nothing.

## Small capitals and red letters

`small_caps` and `red_letter` are inline marks without attributes. HTML is
`<span data-small-caps="">` and `<span data-red-letter="">`. Markdown keeps only
the words.

- The text keeps its own case: *Lord*, not *LORD*. A renderer uses the font's
  small capitals (`font-variant-caps: small-caps` on the web).
- `red_letter` marks words an edition prints in red, such as the words of Jesus.
  Colour MUST NOT be the only sign: a renderer also tells assistive technology.
- An editor keeps both marks and need not offer commands for them.

## Reading settings

Text size, typeface, line spacing and palette belong to the person reading, never
to the document. The four palettes are `system`, `paper`, `sepia` and `night`.
Text takes its colour from the chosen palette, not from the system appearance:
`night` is light text on a dark page at noon.

## Conformance

The JavaScript reference (`src/reading-outline.js`), relaymark-core
(`reading.rs`), Swift (`RelayMarkReadingOutline`) and Elixir
(`RelayMark.Anchor.reading_outline/1`) run the same cases.
