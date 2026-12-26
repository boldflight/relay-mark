# Draft v3 inline-mark projection

This optional projection covers community TipTap/Yjs text runs in an authored
`relaymark-prosemirror-v3` document. It remains closed to product admission and
does not alter the v1/v2 XML contracts. The Yjs document is the collaborative
authority; the portable RelayMark AST is a validated read model.

The v3 mapper represents marks with portable inline wrappers, including the
additive `strikethrough`, `underline`, `highlight`, `superscript`, and
`subscript` inline types from draft suite `0.8.0-draft`:

| TipTap mark | RelayMark inline wrapper |
| --- | --- |
| `bold` | `strong` |
| `italic` | `emphasis` |
| `strike` | `strikethrough` |
| `code` | `code_span` |
| `link` | `link` with `href` |
| `underline` | `underline` |
| `highlight` | `highlight` |
| `superscript` | `superscript` |
| `subscript` | `subscript` |
| `small_caps` | `small_caps` |
| `red_letter` | `red_letter` |

Each wrapper has exactly one `content` child. The canonical outer-to-inner
order follows the installed TipTap schema: link, strong, code span, emphasis,
strikethrough, underline, highlight, superscript, subscript, small capitals, red
letter. Code combines with every other mark and excludes only itself. The six additional marks have no portable attributes; a
colored highlight or another custom mark attribute is rejected. Unmarked text is an inline
`text` node, while a `hardBreak` is a separate `hard_break` sibling. The mapper
does not flatten or silently drop an unknown mark, attribute, or wrapper.

The current Link extension normalizes `target: "_blank"`,
`rel: "noopener noreferrer nofollow"`, `class: null`, and `title: null`.
The portable AST stores its authored `href` and the inverse restores those exact
defaults. A different value or a missing attribute rejects because the AST
cannot preserve it. Link creation and navigation policy remain with the host;
`relay:entity/UUID` is an ordinary authored link destination, not an
authorization grant or server-hydrated label.

The [real community fixture](fixtures/inline-marks-v3-draft.json) contains one
Yjs update, TipTap-normalized ProseMirror JSON, and the exact expected AST. Its
[generator](../../../scripts/collaboration-inline-v3-fixture.mjs),
[JavaScript test](../../../test/collaboration-inline-v3-draft.test.js), and
native projection test verify replay, inverse mapping, Unicode text, formatting,
and a Relay entity link. The [offered-marks fixture](fixtures/inline-offered-marks-v3-draft.json)
also covers their nesting, strict inverse, and stable block IDs. This is a projection proof. Markdown serialization,
all RelayMark directives/widgets, native v3 editing, and live mixed-client
acceptance remain separate release gates.

Readable Markdown writes runs, not single nodes: a mark stays open across the
runs that share it, including over a reference or a line break; code is written
innermost; edge whitespace moves outside bold, italic and strikethrough, which
CommonMark cannot close beside a space; and a letter that would stop a delimiter
from closing becomes a character reference (`**Note:**&#x74;ext`). Markdown has no syntax for
underline, highlight, superscript and subscript, so they are bare `<u>`,
`<mark>`, `<sup>` and `<sub>` pairs, which import reads back; a tag with
attributes or without its partner inside the same emphasis or link stays text,
and literal text that looks like one is escaped. Reading a body
and writing it back is then stable. Small capitals, red letters and agent
authorship have no Markdown form and leave only their words. The
[mark-runs fixture](fixtures/markdown-mark-runs.json) holds the shared cases.
One shape has no reliable CommonMark form: italic and bold that begin or end at
the same point beside other text with no space between them.

The native YSwift adapter also has a bounded text-leaf mutation command. It
validates the whole v3 candidate on a scratch Yrs document before changing the
live replica, preserves marks only for edits inside one existing text run, and
returns the exact Yjs update for the host to persist. Cross-mark replacements
and structural input are rejected without changing the live document. This is
a low-level command, not v3 editor admission or a complete typing path.

For documents accepted by the strict v3 AST projector, the native prose
projector has an explicit v3 mode that retains the existing selection/path map
for basic Markdown blocks and marked text with stable `relaymarkId` attributes.
The legacy mode continues to reject those attributes. Tables and other shapes
outside that attributed-text map remain noneditable, and the app's v3 admission
gate stays closed.

The same bounded text command can locate a paragraph by its stable RelayMark
block ID before editing one current XmlText leaf. A YSwift fixture proves a
spanned table cell's text can change without rebuilding its table, spans, IDs,
or peer-replay bytes. Text edits must stay inside one mark run and at Swift
character boundaries; table structure and full native table UI are still gated.
