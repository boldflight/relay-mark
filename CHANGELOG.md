# RelayMark Git and Swift release notes

## Unreleased: the checklist glyph on Apple

- Swift: every checklist item in the editor and the reading view draws the glyph the web draws, in place of the system's checkbox: a ring, green with a check once ticked. In the editor an item linked to a Task shows the status from `RelayMarkEditorSession.linkedTaskStatus`. All have one size beside the same text, and a checklist line is as tall as a bullet's.
- Swift: checklist titles start in the same column as bullets, ticked or not, at every text size. From about 28 points up they stood further right, and ticked ones further than unticked. The glyph stops growing where it and its gap fill that column, at about 25 points of text.
- Swift: copied checklist items carry the system's box and check markers in rich text. Before, Apple's own apps read them with an empty marker. Pasting rich text with lists into the paper keeps the lists, their ticks, nesting and marks; before, every list became paragraphs.
- Swift fix: lists paste as lists in a paper nobody has tapped yet. Every nested item keeps its own tick, a numbered list goes on at its next number after nested checklist items, and items copied from inside a nested list stay beside each other.
- Swift fix: after a paste the caret stands at the end of the pasted text, and several copied items paste in order. Before, both could land inside the first pasted paragraph.
- Fix, from the next Swift engine: a checklist copied from a web editor pastes with its ticks and nesting. The import refused the checkboxes the web draws.
- Swift: a tap or click on the glyph ticks the item again, and Undo takes it back. A linked item goes to `onLinkedTaskItem`, as before.
- Swift fix: after a tick or typing in the paper, a host's own Undo button changed the document while the paper kept showing the old state. The paper now follows it.
- Swift fix (iPhone and iPad): on the last page of a long text, `RelayMarkReadingView` lost the reader's place by several verses when the device turned or its safe area changed. The place now stays, and the last line is shown whole. A bar that comes or goes over the text moves neither.
- Swift fix: `RelayMarkReadingView` keeps the words exactly where they are when text above them comes or goes, also at the very start of the text. Before, the page moved by up to a line. On the Mac it could also lose the place by a page. When the width or the settings change, the line that holds the place starts the page, as before.
- Swift fix (iPhone and iPad): once a keyboard had been up anywhere in the app, unfolding, turning or resizing it scrolled a `RelayMarkReadingView` that had been tapped to its selection, or to the start of the text without one. It now keeps its place.
- Swift fix: a chip in a line, such as a tag, has the same size on every screen and before and after a resize. It could change by a fraction of a point.

## Unreleased: the source compiler

- Fix: a block without a body, such as a lone `@UrlRef(...)`, no longer takes the next block's lines as its own. It keeps its attributes and is reported at its line. A `{` on a line of its own still opens the body.
- Fix: text between an opening `---` and the next one is no longer dropped. With a blank line after the opening `---` it is text, and a frontmatter line that is not a field is reported at its line.
- `relaymark compile` prints the problems to stderr when it exits 1.

## Unreleased: marks around inline code

- Readable Markdown writes a reference label as it reads; on Apple from the next Swift engine. Before, one underscore, asterisk, quote, angle bracket or exclamation mark turned the whole label into `\u` escapes. A label keeps the escapes when it has a square bracket, backslash, backtick, bar or line break, starts with a quote, has outer spaces or is longer than 333 UTF-16 units. The stored source and the schema hash do not change.
- Fix, on Apple from the next Swift engine: a reference in a table cell, or right after an exclamation mark, imports from Markdown as the reference. Before, it came back as literal brackets, and in a cell one of them was lost.
- Fix, on Apple from the next Swift engine: Markdown that opens with a divider and has another later imports as written. Before, the text between them was refused as invalid frontmatter. Frontmatter has its first field on the line after `---`.
- `code` combines with every other mark: bold, italic, struck, linked and agent-written text can hold inline code. Before, importing Markdown dropped the marks around a code span. The editor schema hash changes; a TipTap host sets `excludes: 'code'` on its Code mark.
- Readable Markdown keeps a mark open across the runs that share it, so a bold phrase with code, italic or a reference in it reads back as it was written. Before, it closed and reopened every mark on every run and left spaces inside the delimiters, and the next import turned those delimiters into literal asterisks. Shared cases: `spec/relaymark/collaboration/fixtures/markdown-mark-runs.json`.
- Underline, highlight, superscript and subscript, which readable Markdown writes as `<u>`, `<mark>`, `<sup>` and `<sub>`, import back as those marks. Before, they came back as literal tags. A tag with attributes or without its partner stays text, and literal text that looks like one of these tags is written escaped.
- Swift: Inline Code no longer clears bold, italic, strikethrough or a link, those commands no longer clear code, and inline code takes a link.

## Unreleased: long-form and reference text

- `spec/relaymark/reading/README.md` says how a document carries verses, poetry, notes, small capitals and red letters. Verse numbers, poetry and notes use existing constructs. New: the attribute-free inline marks `small_caps` and `red_letter`, and the document annotation type `passage`. New engine job `reading_outline`, with shared cases in JavaScript, Rust, Swift and Elixir.
- The editor schema hash changes, so every client updates together, the engine artifact is rebuilt, and hosts restamp stored documents.
- Swift: `RelayMarkReadingView`, a read-only view with `RelayMarkReadingSettings` (text size, typeface, line spacing, and the palettes System, Paper, Sepia and Night), `RelayMarkReadingInsets`, and `RelayMarkReadingPosition`, which goes to a passage or anchor and reports the passage at the top. VoiceOver stops at each passage. The shared palette colours are in `spec/relaymark/reading/palettes-v1.json`.

## Unreleased: anchors for ink and comments

- One anchor contract for ink and comments (`spec/relaymark/annotations/README.md`): a Yjs range, block offsets and a text quote. An anchor resolves to `attached`, `changed` or `detached`; it notices *Jane* becoming *June* or *Janet* and never moves to a similar word by itself. New engine jobs `anchor_blocks`, `capture_anchor`, `resolve_anchor`, `order_annotations` and `place_drawing`, with shared cases in JavaScript, Rust, Swift and Elixir. The engine artifact must be rebuilt.
- Swift: `RelayMarkAnchor`, `RelayMarkDrawingPlacement` and `RelayMarkNativeDocument.anchorPoint(_:)`. Breaking: `RelayMarkRelativeRange` moved from `RelayMarkNativeCollaboration` to `RelayMarkSwift`, and the anchor inside a document annotation is now `RelayMarkAnnotationAnchor`.
- Breaking: layer items beside the same block keep their order. A then B after a paragraph composed as paragraph, B, A.
- Breaking: the document's `annotations` no longer admits the personal types `comment`, `private_note` and `highlight`. The editor schema hash is unchanged.
- No drawing format is admitted yet.
- Breaking: the Swift package needs macOS, iOS and visionOS 27.2.

## Elixir adapter 0.7.13

- A layout only arranges blocks. `relay.layout` has `columns` (1 to 4, default 1), `style` (plain, lead, steps, cards, highlight; default plain) and an optional `label` for screen readers. Breaking: `mode` is gone (columns say it), and so are the styles hero, story, card, comparison, pricing, cta and editorial. Sections come from headings, never from a layout.
- A layout holds any block, form questions included, as a callout does. A directive specification that names no `allowed_types` means any block.
- Breaking: `page_break` is no longer a question type. A form's pages come from its headings.
- The manifest's `layouts` always carry `columns` and `style`. The editor schema hash changes, so every client updates together, the engine artifact is rebuilt, and hosts convert and restamp stored documents.

## Elixir adapter 0.7.12

- `relay.layout` is a section: it gains an optional `style` (plain, hero, story, cards, card, comparison, pricing, cta, editorial) and may hold quotes, lists, task lists, code, rules, images, tables, callouts, videos, buttons, anchors and nested layouts besides its earlier children. The style is presentation only and appears in the manifest's `layouts` (and `RelayMark.Manifest.Layout.style`); a renderer that does not know a style shows the children in source order. Link to a section with an `@Anchor` inside it, which keeps one collision-checked set of fragment names. Breaking: the editor schema hash changes (new `section-layout` conformance fixture; the admitted descriptor moves with it), so every client updates together and stored documents are restamped by the host.
- Source import: a directive's body loses its indentation (the header's own plus two spaces) before it is read, so a nested directive's indented body imports as Markdown instead of an indented code block, in the JavaScript and Rust readers alike.

## Next Swift release (after 0.7.10)

- Hosts can set the paper's prose colour: `RelayMarkEditorAppearance.textColor` (an adaptive `NSColor`/`UIColor`) replaces the system label for body and heading text, at rest, while editing and in typed text. Subdued text keeps the system's secondary colour. Nil keeps the system label. No engine artifact, contract or Elixir change.

- The editor schema allows the section form of `relay.layout` (a `style` and the wider children above) and its hash changes, so the engine artifact is rebuilt and pinned for this release. `RelayMarkLayout.style` carries the section style from the manifest.

- Hosts can insert a pre-resolved ordinary link through the existing reference selection fence, persistence journal and undo owner (`insertReferenceLink`). Breaking: `RelayMarkLinkService` supplies `handlesLink` and `activateLink`, so paper and native-table links route through one host capability on both AppKit and UIKit. No document node, contract, engine artifact or custom text geometry changes.

- `RelayMarkEditorCore` is a new product holding `RelayMarkEditorSession`, its editing APIs (`ReferenceInsertion`, linked-task status, sections, task drafts), `RelayMarkEditorCommand` and the `RelayMarkTaskGlyph` value without SwiftUI, AppKit or UIKit; `RelayMarkEditor` keeps the views and depends on it. Breaking: import `RelayMarkEditorCore` for those types; `RelayMarkTaskGlyph.tint` is a `RelayMarkTaskGlyph.Tint` (`neutral`, `red`, `orange`, `blue`, `green`) whose `color` RelayMarkEditor supplies, `RelayMarkTaskGlyph.neutral`/`.done` colours are gone, and `RelayMarkEditorCommand.shortcut` is a platform-neutral `Shortcut` whose `keyboardShortcut` RelayMarkEditor supplies.
- `RelayMarkTaskGlyph` is 18 pt on every surface beside text (`size` 18, `sizePerPoint` 18/15), the web's 18px. The ring is a ninth of the diameter (`strokeRatio` 2/18) and `stroke(diameter:)` rounds it to whole points as browsers round the web's border: 2 at 16 and 18, 3 at 24 and 30, 6 at 52. The in-progress half sits one ring inside the ring. The engine artifact, document contract and Elixir package are unchanged.

## [0.7.10] - 2026-11-06

- Swift editors can use `RelayMarkEditorServices.layout = .content` inside a host-owned scroll. TextKit measures the natural content height, including wrapping, attachments and the final empty line, and caret reveal reaches the parent scroll on AppKit and UIKit. Standalone editors retain their scrolling viewport by default.
- Layout changes retain the native input client, marked text, canonical undo and accessibility behavior. The engine artifact, document contract and Elixir package are unchanged.

## Elixir adapter 0.7.9

- Empty document in the JS reference: `normalizeDocument`, `serializeDocument`,
  the snapshot conversions and `projectDocumentMarkdown` accept zero blocks
  (they threw `Invalid content for node doc`), matching relaymark-core, the
  Elixir adapter and Swift. `spec/relaymark/editor/empty-document-v1.json` now
  runs in the JS suite too.

## Next release (after 0.7.8)

- Swift `RelayMarkNativeRichEditing.appendParagraph(document:id:text:expectedSnapshot:)`
  appends literal human text as one root paragraph through the shared root
  replacement (one maintained ReplaceStep). Newlines become hard breaks, never
  Markdown; the exact snapshot and a caller-chosen unique `relaymarkId` are
  checked before any write, so a retried append is recognisable by its ID.
  Talk to Relay dictation uses it on Apple.

## Elixir adapter 0.7.8 and engine

- Empty document: an empty fragment, the empty document and the empty body agree
  in relaymark-core, the Elixir adapter, the JS reference and Swift
  (`spec/relaymark/editor/empty-document-v1.json`). The native editor shows an
  empty fragment as one empty paragraph, in the view only, and writes it with
  the first edit in the same update and undo item; the `/checklist` command and
  every first action work on an empty paper (`RelayMarkNativeDocument.editingTree`).
- `collection_set` (relaymark-core job, Swift `RelayMarkCollectionSet`): the
  smart-list evaluator for Composer sets, checked against the 51 shared cases in
  `spec/relaymark/collection-set-v1.json` (vendored from relay-elixir
  `test/fixtures/collection_set_v1.json`, SHA-256 pinned): ordering, filters,
  ICU root collation, manual `order_key` order, paging and type/status Groups
  v1. A collection is `partial` only when named in the new `serverProjected`
  input (the population manifest's `server_projected`) or not held; shared,
  other-workspace and query-listed collections are evaluated locally. Date
  Groups (`Grouping.date`, `Query.timezone`, `Groups.dateContext`/`sortKeys`)
  group by local date in the settings timezone, using `jiff` with its bundled
  tz database (IANA tzdata 2026e; about 0.9 MB more per engine slice). No
  JavaScript runtime here; the web keeps its own module.

## Elixir adapter 0.7.7

- The Hex package ships the browser settings rebase (`settings-rebase.js`) and
  `settings-rebase-v1.json`. CI fails when the committed package files differ
  from a fresh `npm run build:collaboration`.

## Elixir adapter 0.7.6

- relay_mark_elixir 0.7.5 shipped an incomplete native source; do not use it.
  0.7.6 ships the complete engine, and a release gate
  (`scripts/check-elixir-package.sh`) now compiles the built package as a
  dependency and builds the docs with zero warnings before any publish.

## Unreleased (0.7.5)

- Form question and option settings are ONE aggregate `settings` attribute
  end to end, as stock y-tiptap and the server store it, and per-key storage is
  deleted for good. The engine's `encode_attributes` emits the settings object
  itself (`{}` when absent), never a `settings: true` marker or `settings:<key>`
  fields; `decode_attributes` reads only the aggregate and refuses per-key
  fields and the marker. `PMYXmlBridge` therefore writes one `settings`
  attribute for a native edit of a question. The `aggregate_settings` job,
  `importAggregateSettingsSnapshot` and the per-key key codec are removed, the
  attribute policy loses `presence`, `field_prefix` and `key_encoding`, and
  the contract `schema_hash` changes with it. Engine refusals keep their job
  and reason as `RelayMarkSourceCodec.Failure.engineRefused(job:reason:)`
  instead of collapsing into `invalidAuthoredDocument`; hosts log the reflected
  error and show their own copy.
- `admitDescriptor` (JavaScript), `relaymark_core::admit_descriptor` (job
  `admit_descriptor`), `RelayMark.Contract.admit/1` and
  `RelayMarkContract.admit(descriptor:)` read a document descriptor only when it
  is exactly the runtime's own contract, including its physical `schema_hash`.
  Shared cases: `spec/relaymark/editor/descriptor-admission-v1.json`.
- `settings_rebase` (relaymark-core job, JavaScript mirror, Swift editor model):
  a client-only layer for concurrent changes to one question's settings. When a
  client's unconfirmed settings edit is overwritten, it re-applies only its own
  changed keys onto the incoming value in one follow-up write, sent as a local
  edit with an untracked origin so undo needs no retention. Storage and wire
  stay one whole `settings` attribute, byte-identical to stock y-tiptap
  (`spec/relaymark/editor/y-tiptap-settings-v1.json`). Native documents retain
  deleted items so the rebase can retire its undo step, and the YrsDoc in
  `crates/yniffi` accepts a fixed client id for deterministic tests.
- Swift only: callouts and form question cards share one TextKit 2 block
  decoration. The form answers overlay (answers API, slot host, Selected chip,
  and the question projection's option and label ranges) is removed; question
  cards keep only the card.
- A host can lay SwiftUI content out above the paper's text inside the UIKit
  editor's own scroll with `RelayMarkEditorServices.header`
  (`RelayMarkEditorHeader`): it scrolls away with the text, the text starts
  below its height as that changes, VoiceOver reads it first, and a tap in it
  ends typing. TextKit 2 viewport layout is unchanged; typing never touches
  the header. AppKit ignores it.
- VoiceOver hears what the checklist item at the caret is: the paper view's
  custom content reads "Checklist item" with the value "Draft task" or "Task",
  at high importance, on AppKit and UIKit alike, since the checkbox is drawn
  rather than read. `RelayPaperTextEditing` exposes `armedTaskDrafts` for it.
- A checkbox tap during IME composition commits the composed title first, then
  ticks the item and finishes its draft, on both text views (Douglas, M10).
- The Swift editor makes checklist items draft Tasks as the web does. A typed
  `[ ] `, the Checklist command on an empty line and Return in an armed item
  arm one; leaving it, Return and ticking it finish it, and
  `RelayMarkEditorSession.onTaskDraftsFinished` hands the host each finished
  `RelayTaskDraft`. Hosts turn this on with `createsTaskDrafts`, and arm or keep
  items local with `armTaskDrafts(_:)` and `keepTaskDraftsLocal(_:)`.
  relaymark-core's task_draft jobs decide, reading an outline of the task items
  only; nothing runs while no draft is armed. A peer's edit that shifts the text
  never finishes a draft. `RelayMarkNativeDocument.taskTitleAnchor(itemPath:)`
  gives the Yjs anchor task creation sends, as y-prosemirror makes it.
  `onTypedShortcut` is gone; nothing used it.
- relaymark-core decides which checklist items are draft Tasks, for every
  editor, through three jobs. `task_drafts` lists the unlinked task items, with
  each item's title, its parent Task and an operation id derived from its block
  identity. `task_draft_arm` gives the armed set after an editing event: a typed
  checklist, the Checklist command (empty items only), Return in an armed item,
  explicit arm and disarm, and remote, pasted or history changes, which only
  prune. `task_draft_boundary` lists the armed drafts that Return, a caret move or
  a checkbox tap finishes. The armed set stays the client's own state, never the
  document's. The cases are in `spec/relaymark/editor/task-drafts-v1.json`, the
  first `cases` fixture in the conformance suite: the reference runtime
  (`src/task-drafts.js`) and the Rust engine run them by job name.
- The package links one Rust library. `RelayMarkFFI.xcframework` now holds
  `crates/relaymark-apple`, a megazord static library built from
  relaymark-ffi and yrs's binding `crates/yniffi` (vendored from Relay's
  yswift fork at the same Yrs revision), with one C module, `RelayMarkFFI`,
  under the separate Swift modules. YSwift's Swift sources are package
  targets, and the yswift package dependency is gone. Apps and test bundles
  that linked both former static libraries had two Rust standard libraries
  and failed on a duplicate `rust_eh_personality`. `Origin.origin` is now
  `Data` ([one Rust library on Apple platforms](docs/engineering/apple-rust-library.md)).
- Tag atoms accept normalized Relay tag names from any script (`#仕事`,
  `#ラーメン`, `#二〇二六年`): a lowercase, modifier or other letter, decimal
  digit or letter number first, then those, combining marks and `-`. `_` is no longer part of
  a tag name, matching the Relay server, which has always turned it into `-`. The JavaScript runtime, relaymark-core and the
  Swift native projection share the rule, checked against Relay's tag-name
  table in `spec/relaymark/conformance/tag-names.json`. ASCII names are
  unchanged.
- iOS: a tap in a paper places the caret and shows the keyboard again. The
  editor's task-checkbox tap now recognizes alongside UITextView's own taps
  instead of winning over them, which had left papers impossible to focus.
- `RelayMarkSourceCodec`, HTML and clipboard import and the attribute codecs
  run in relaymark-core, the canonical Rust engine the server also uses,
  through `RelayMarkFFI.xcframework` (uniffi; Apple silicon slices for iOS,
  macOS and visionOS, built by `scripts/build-swift-engine.zsh` and fetched
  from an `engine-<commit>` release asset). The bundled
  `document-source.js` is gone; output is byte-identical.
- Editor commands (lists, tables with `fixTables`, marks, blocks), step
  application, the causal write plan and clipboard anchor and heading plans
  also run in relaymark-core, a port of prosemirror-model/-transform/
  -commands/-schema-list/-tables checked against recorded JavaScript output.
  `content-edit-runtime.js` is removed, and no Swift product imports
  JavaScriptCore.
- Adds `RelayMarkAgentAuthorship.markDocument(_:runID:)`, which marks a whole
  document's text, code excepted, as one agent run's `ai_authored` text, for
  a generation a client builds itself.
- Adds `RelayMarkEditor`, the native TextKit 2 editor for RelayMark papers on
  macOS and iOS, moved from relay-swift: an editor session over one Yjs
  replica whose edits re-render only the nodes they change, tables as
  attachments, Find, accessibility, and `RelayMarkEditorServices` for a
  host's images, rich paste, links and paper controls. It imports no host
  module. Its tests and 1 KB/1 MB edit-cost gates run here
  ([native editor architecture](docs/editor-architecture.md)).
- Splits the ProseMirror port into `RelayMarkModel`, with no Yjs or UI
  dependency; `RelayMarkNativeCollaboration` keeps the Yjs binding.
- The Swift package's platforms are now macOS, iOS and visionOS 27.0, which
  the editor's TextKit 2 requires.
- Removes `RelayMarkAttributedTextCodec`, which parsed Markdown with Apple's
  `AttributedString(markdown:)` beside the canonical engine. Swift reads and
  writes RelayMark source only through `RelayMarkSourceCodec`.
- Clipboard HTML from other applications imports with the web editor's TipTap
  paste rules; a paste service also receives the clipboard's plain text.
- Writing a paper into the replica no longer holds every node's bridged copy at once.

- Removes the custom history and attribution adapters retired by Relay's
  October 18 standard collaboration decision (`adapters/collaboration`: text
  items, prose operations and lineage, history and placement lineage, format
  attribution, attribution records and the collaboration runtime), the Yjs
  history hook and y-tiptap history-selection patches with the test loader that
  applied them, their generators, probes, docs, tests and fixtures. Tests now run
  against stock Yjs and y-tiptap, as the web editor does.
- Removes the dead content-edit proof runtime: witness preparation, the
  command producer, mutation replay and its observer, owned command groups and
  history persistence, reviewed recovery, document patches and source
  identities, with their tests and recorded fixtures. The native editing
  runtime keeps HTML and clipboard import, the attribute codec, maintained
  commands, clipboard navigation plans and the causal write plan
  (`spec/relaymark/collaboration/content-edit.md`).
- Native editing takes the `ai_authored{run_id}` mark. The rich prose
  projection carries it as `RelayMarkAIAuthoredAttribute` (the run id), the
  native AST projection and `RelayMarkInline.runID` keep it, and the portable
  snapshot and typing-attribute validation accept it. Text a person types or
  pastes through `RelayMarkNativeRichEditing` or `typeText` never carries it, even inside
  agent text; Return, undo and peers' updates keep it.
- Removes the Swift collaboration proof machinery under Relay's standard
  collaboration plan: the JavaScriptCore Yjs replica
  (`RelayMarkCollaborationDocument` and `yjs-runtime.js`), the content-edit
  witness, owned-history groups and archives, identity/text-item capture,
  reviewed-recovery import and the source-reference codec calls.
  `RelayMarkLocalTransaction` now carries only its id, update and input intent.
  `RelayMarkNativeDocument` keeps a plain Yrs `UndoManager` for its own origin,
  with `editorCommand(separateUndoItem:)` grouping a typing burst into one undo
  item, and garbage-collects deleted content. `RelayMarkRelativeRange` replaces
  the replica's relative range type.

- Repairs canonical browser history restoration after Yrs sorts mark attribute
  keys, reconstructing the known producer encoding against the unchanged
  original archive hash. The detached repair preserves selective Undo/Redo and
  rejects unsupported legacy shapes and corrupted content or identity.

- Preserves insertion-time empty callout source in retained revisions by creating
  one deterministic empty body paragraph across JavaScript, Elixir and Swift.
  Existing callout appearance/title and strict AST/XML validation remain intact.

- Normalizes valid empty and nonparagraph-first CommonMark list items into the
  existing paragraph-first editor grammar without dropping source blocks or
  changing their IDs; preserves marked text surrounding hard breaks.
- Adds shared JavaScript/Elixir source-compatibility fixtures. Canonical contract
  1 and the Swift document model remain unchanged.

- Clarifies the cross-platform boundary: Agent Paper is the editable RelayMark
  document surface, while entity/page chrome and collection engines belong to
  hosts.
- Defines transient decision and confirmation controls as non-authored runtime
  UI until a portable directive is standardized.

## 0.6.0

- Adds a generic Swift `AttributedString` authoring bridge for readable
  RelayMark prose and canonical `relay:` entity links without moving host UI,
  entity resolution, or authorization into the portable adapter.
- Implements the portable `0.6.0-draft` contract while preserving valid
  pre-1.0 document meaning and public Swift adapter source compatibility.
- Advances the portable contract to `0.6.0-draft` with additive Agent Paper
  entity-reference, property-sheet, bound-data-view, and layout directives.
- Adds registry-owned renderer capability negotiation with deterministic
  fallbacks and canonical source serialization for the supported authoring
  subset.
- Adds portable semantic layer roles, anchors, placement, and missing-anchor
  fallbacks over already-authorized contributions, without ACLs or private
  resolved values.
- Adds shared Task, Person, Collection, and layered Meeting conformance
  fixtures plus matching generic Swift and Elixir value models.

- Makes the portable conformance-suite version the cross-runtime compatibility
  identity while allowing Git/Swift and Hex adapter releases to version and
  ship independently.
- Removes the private npm version and redundant nested Swift manifest so
  distribution versions have one owner per ecosystem.
- Adds a shared contract-version check and cross-runtime CI for the reference
  runtime, Swift adapter, and Elixir adapter.

## 0.5.3

- Lowers both Swift package manifests to iOS, macOS, and visionOS 26.5 so
  Xcode 26.5/Xcode Cloud consumers can import `RelayMarkSwift`.
- Leaves the portable RelayMark contract, schemas, fixtures, and Elixir
  implementation unchanged. The Git/Swift and Hex versions happened to
  coincide for this release; that is not a lockstep versioning requirement.

## 0.5.2

- Bundles the canonical projection-manifest schema alongside the document and
  diagnostic schemas.
- Adds `RelayMark.validate_manifest/1` so host applications can validate
  manifests without reaching into package filesystem internals.

## 0.5.1

- Publishes the generic Elixir adapter as the `relay_mark_elixir` Hex package.
- Bundles the canonical document and diagnostic schemas plus directive registry
  required to compile and validate documents without a repository checkout.
- Verifies packaged schema and directive bytes against the canonical
  `spec/relaymark/` sources before release.
- Adds Hex package metadata, generated documentation, and package-consumer
  verification while leaving the portable `0.5.0-draft` contract unchanged.

## 0.5.0

- Adds the normative `relaymark.agent_answer.v1` profile for bounded answered
  and insufficient-evidence papers with exact question identity.
- Adds canonical answered and refused Scripture Ask AST/manifest fixtures to the
  shared conformance suite.
- Enforces the profile's outcome, structure, evidence, and read-only boundaries
  with portable diagnostics in the reference runtime and both generic adapters.
- Adds reusable transported AST/manifest pair validation that rejects canonical
  projection, action, and answer-content drift.
- Adds a machine-readable SHA-256 receipt asserted by JavaScript, Swift, and
  Elixir against the same exact answered and refused fixture bytes.
- Makes Scripture Ask validation an explicit host action-context policy rather
  than document-inferred state.
- Makes every transported-pair gate run the canonical document shape and full
  directive semantics before projection, including nested Relay blocks.
- Rejects malformed UTF-8, non-scalar strings, and non-portable JSON before
  binding exact-byte digests; valid escaped non-BMP scalars round-trip across
  JavaScript, Swift, and Elixir.

Existing AST and manifest documents remain version 1. The profile uses existing
headings, paragraphs, claims, source bundles, evidence references, resources,
and manifest projections.

## 0.4.1

- Keeps the canonical Elixir JSON Schema 2020-12 validator compatible with
  host applications using Decimal 3.
- Preserves the RelayMark document-validation API and portable diagnostics.

## 0.4.0

- Adds the portable `relaymark.scripture_release.v1` resource profile.
- Adds lossless `relaymark.scripture_span.v1` evidence selectors with
  chapter-or-section coordinates and string verse labels.
- Projects immutable Scripture release identity and provenance through existing
  `relay.evidence_ref` manifest sources.
- Adds matching Swift and Elixir typed adapters plus one shared AST/manifest
  conformance fixture.

Existing AST and manifest documents remain version 1. Existing generic resources
and evidence references retain their 0.3 behavior.
