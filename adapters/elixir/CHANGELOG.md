# RelayMark Elixir adapter release notes

## Unreleased

- `RelayMark.project_document_markdown/1` writes a reference label as it reads.
  Before, one underscore, asterisk, quote, angle bracket or exclamation mark
  turned the whole label into `\u` escapes. A label with a square bracket,
  backslash, backtick, bar or line break, a leading quote or outer spaces, or
  longer than 333 UTF-16 units, keeps them. The stored source and the schema
  hash do not change.
- `RelayMark.parse_document/2` and `import_source/2` keep a reference in a table
  cell or right after an exclamation mark. Before, it came back as literal
  brackets, and in a cell one of them was lost.
- `RelayMark.parse_document/2` and `import_source/2` read a body that opens with
  a divider and has another later. Before, the text between them was refused as
  invalid frontmatter.
- `<u>`, `<mark>`, `<sup>` and `<sub>` pairs import as the marks they are
  written from, not as literal tags.
- `RelayMark.import_source/2` keeps the marks around inline code, and
  `RelayMark.project_document_markdown/1` keeps a mark open across the runs
  that share it, so a body read and written back is unchanged. `code` excludes
  only itself; the editor schema hash changes.

- Inline marks `small_caps` and `red_letter`, the document annotation type
  `passage`, `RelayMark.Anchor.reading_outline/1`, and
  `priv/collaboration/reading-outline.js` for the browser. The editor schema
  hash changes.

- `RelayMark.Anchor`: anchors for ink and comments (`blocks/1`, `capture/1`,
  `resolve/1`, `order/1`, `validate/1`, `validate_annotation/1`), their JSON
  Schemas, and `priv/collaboration/anchors.js` for the browser.
- Breaking: a document's `annotations` no longer admits `comment`,
  `private_note` or `highlight`. The editor schema hash is unchanged.

## 0.7.13

- A layout only arranges blocks: `columns` (1 to 4, default 1), `style`
  (plain, lead, steps, cards, highlight; default plain) and an optional
  `label`. Breaking: `mode` and the styles hero, story, card, comparison,
  pricing, cta and editorial are gone. A layout holds any block.
- Breaking: `page_break` is no longer a question type; a form's pages come
  from its headings. The editor schema hash changes.

## 0.7.12

- A layout can be a page section: an optional `style` (plain, hero, story,
  cards, card, comparison, pricing, cta, editorial) and wider children,
  including nested layouts. `RelayMark.Manifest.Layout.style` carries it.
  A nested directive's indented source body imports as Markdown. The editor
  schema hash changes.

## 0.7.11

- Preserve authored video width through collaborative editing and HTML.
  The editor schema hash changes. Existing video blocks default to full width.

## 0.7.10

- Update the packaged collaboration dependencies and Rustler to current releases.
  Native list Delete follows the same textblock join as TipTap 3.34, preserving
  web and Apple editing conformance at nested list boundaries.

## 0.7.9

- The packaged JS document source (`priv/collaboration/document-source.js`)
  accepts the empty document, completing 0.7.8: `serializeDocument`,
  `normalizeDocument`, `documentToSnapshot`, `snapshotToDocument` and
  `projectDocumentMarkdown` no longer throw `Invalid content for node doc` on
  `{"type":"relaymark.document","blocks":[]}`. The empty document normalizes to
  itself and projects body `""` and html `""`; its metadata is still validated.
  The ProseMirror schema keeps `doc` as `block+`, with the same single exception
  for the empty doc as the Rust engine. The JS suite now runs
  `spec/relaymark/editor/empty-document-v1.json`.

## 0.7.8

- The empty document is valid everywhere. An empty fragment, the empty document
  (`{"type":"relaymark.document","blocks":[]}`) and the empty body agree, as
  y-prosemirror stores an empty body: `RelayMark.DocumentXML.from_document/1`,
  `to_document/1` and `normalize_document/1` round-trip zero blocks,
  `RelayMark.project_document/1` returns body `""` and html `""`, and the
  packaged JS adapter (`priv/collaboration/document-adapter.js`) accepts them.
  The empty paragraph exists only in an editor's view; nothing writes it. Shared
  cases: `spec/relaymark/editor/empty-document-v1.json`.
- The packaged engine adds the `collection_set` job, the smart-list evaluator
  for Composer sets (filters, sorts, source orders, manual `order_key` order,
  paging and type/status Groups v1 metadata), checked against
  `spec/relaymark/collection-set-v1.json`. Names order by the ICU root collator
  (`icu_collator`, a new dependency of the native crate). The job takes an
  optional `server_projected` list of collection ids: those and collections
  whose card is not held answer `partial`; every other collection, shared and
  query-listed ones included, is evaluated locally. The job also takes `timezone` and `groups.grouping: "date"`
  (local-date groups, keys and `sort_keys` only), resolving zones with `jiff`
  and its bundled tz database (IANA tzdata 2026e), a new dependency of the
  native crate.

## 0.7.7

- Ships the client-only settings rebase for browsers:
  `priv/collaboration/settings-rebase.js`, a self-contained bundle, and its
  shared contract `priv/relaymark/editor/settings-rebase-v1.json`, so the web's
  question block applies the same rule as relaymark-core and Swift.

## 0.7.6

- 0.7.5 shipped an incomplete native source; do not use it. Its package lacked
  the engine modules `input_rules`, `settings_rebase` and `task_drafts`, so the
  NIF failed to compile. 0.7.6 contains the same engine as 0.7.5, complete.
- The package's engine copy is rebuilt from scratch on every `mix hex.build` and
  `mix hex.publish`, and the build fails if a declared engine module or included
  file is missing.

## 0.7.5

- Question and option settings are one aggregate `settings` attribute, written
  and read whole like stock y-tiptap does; per-key `settings:<key>` fields and
  the `settings: true` marker are refused, and
  the former `import_aggregate_settings_snapshot` function is gone. The
  contract `schema_hash` changes.
- `RelayMark.Contract.admit/1` reads a document descriptor only when it is
  exactly this runtime's own contract, including its physical `schema_hash`
  (job `admit_descriptor`).
- The packaged engine adds the client-only `settings_rebase` job (a concurrent
  change to one question's settings keeps both sides' keys; storage stays the
  one aggregate attribute) and `admit_descriptor`. Question cards are
  Swift-only and change nothing here.

## 0.7.4

- Tag atoms accept normalized Relay tag names from any script (`#仕事`,
  `#ラーメン`), checked against Relay's shared tag-name table. `_` is no
  longer part of a tag name, as on the Relay server.

## 0.7.3

- Licensed under MIT OR Apache-2.0 (Copyright Bold Flight LLC); the package
  ships `LICENSE-MIT`, `LICENSE-APACHE` and `THIRD_PARTY_NOTICES.md`.
- `relaymark-core` frees each intermediate tree as soon as the next is built,
  lowering peak memory on large documents; conversion output is unchanged.
- The NIF runs engine jobs through the shared `relaymark-core` job table.

## 0.7.2

- Every conversion and validation now runs in `relaymark-core`, the canonical
  RelayMark engine in Rust, through one NIF compiled from source (Rust 1.99.1;
  the package ships the engine under `native/`). Inputs above 4 KB run on a
  dirty CPU scheduler. `DocumentSource`, `DocumentRenderer`, `DocumentImport`,
  `SemanticValidator`, `ManifestProjection`, `FormPublicationImport`,
  `CollaborativeProse`, `AgentSuggestion`, `Link` and `DocumentDirectives` are
  gone; `DocumentXML`, `Schema`, `AgentAnswer`, `InlineAtoms`, `PaperControl`
  and `EntityReference` are thin calls into the engine. The `mdex` and `jsv`
  dependencies are replaced by `rustler`.
- Output now matches the JavaScript reference byte for byte: the stored source
  writes keys in the reference runtime's order rather than sorted, unmarked
  snapshot text runs carry `"attributes": {}`, Markdown is read as markdown-it
  reads it, a mark nested in the same mark merges instead of refusing the
  document, and a historical paragraph without a body imports empty. Error
  `reason`s are the engine's messages, and a malformed `@Button(...)` line
  stays ordinary text, as on web.
- `validate_document/2` crosses the NIF once, checking the JSON Schema and the
  RelayMark rules in one call. The schema check accepts `maxLength` (an
  `ai_authored` `run_id` is at most 64 characters) and parses its schemas and
  patterns once, so a 100 KB paper validates in milliseconds.

- Stops packaging the custom history and attribution adapters
  (`text-items.js`, `prose-operation.js`, `prose-lineage.js`,
  `history-lineage.js`, `placement-lineage.js`, `format-attribution*.js`,
  `attribution-record-codec.js`, `collaboration-runtime.js`) and the
  `yjs-history-hook.mjs` and `y-tiptap-history-selection.mjs` build patches.
  No consumer imported them.
- Removes `RelayMark.ContentEdit` and its packaged proof bundles
  (`content-edit-runtime.js`, `content-edit.js`, `content-edit-mutation.js`,
  `content-edit-observer.js`, `owned-command-group.js`,
  `owned-history-branches.js`), and with them the `quicksand` dependency.
  No consumer called them.
- `priv/collaboration/document-source.js` and `document-inline.js` accept
  `ai_authored` in the portable snapshot (`snapshotToDocument`) and in
  `validateTextAttributes`, which refused it in 0.7.1.

## 0.7.1

- Adds the non-inclusive `ai_authored` mark (attribute `run_id`, 1 to 64
  characters) for agent-written text. The AST carries it as an
  `ai_authored` inline wrapper with `run_id`; HTML renders it as
  `span[data-ai-authored][data-run-id]`; Markdown and canonical text keep
  only the words. The editor schema hash changes; contract 1 is otherwise
  unchanged.

## 0.7.0

- Raises the document bound from 4,096 to 131,072 identified blocks, counted
  at every nesting level, as the specification now states. It is a sanity
  bound; a host's state budget is reached first. Documents between the two
  bounds that 0.6 refused as `:block_limit` now decode.
- Ships `priv/collaboration/editor.js`, a 1.4 KB ESM module with the canonical
  editor schema factory and covered table-row normalizer for TipTap hosts
  that bind stock y-prosemirror, without the content-edit proof bundle.
- Keeps canonical contract 1 and the physical schema unchanged.

## 0.6.6

- Restores canonical marked-paper history after the server codec sorts mark
  attribute keys. Reconstructs the schema-defined producer encoding on a
  detached cut and requires the original stored byte hash to match exactly.
- Preserves original archives, peer prose, CRDT identities and selective
  Undo/Redo. Unknown, incomplete or nested custom attribute shapes remain
  retained and refused; corrupt values, hashes and identities still fail.
- Keeps canonical contract 1 and the physical schema unchanged.

## 0.6.5

- Imports empty Callout source as a canonical callout with one deterministic
  empty paragraph, preserving its attributes and optional title. This covers
  retained insertion-time editorial revisions without discarding their source.
- Keeps canonical contract 1 and strict document/XML admission unchanged.

## 0.6.4

- Loads directive definitions from installed application resources, so source
  imports work when the release no longer contains its compilation checkout.
- Preserves empty and nonparagraph-first CommonMark list items by adding a
  deterministic leading paragraph without changing existing child identities.
- Preserves marked ordinary wiki text and text on either side of a hard break;
  reference atoms retain identity while surrounding text keeps its marks.
- Applies registered defaults to directives with no explicit attribute list.
- Keeps canonical contract 1 unchanged and adds shared source-import fixtures
  plus an isolated runtime-resource regression.

## 0.6.3

- Restores the canonical fieldwise settings codec and finite
  the former `import_aggregate_settings_snapshot` entry point that
  were omitted from the 0.6.2 Elixir adapter integration. The existing packaged
  policy remains authoritative across JavaScript, Swift and Elixir.
- Current XML projections emit and require canonical physical settings. Detached
  legacy previews return a validated conversion plan; canonical previews remain
  unchanged, and mixed or malformed inputs return no partial result. Hosts retain
  authority over original bytes, physical history cuts and live installation.

## 0.6.2

- Ships the approved canonical contract 1 document adapter and bundled collaboration
  resources. Hosts must convert retained prerelease documents before admitting them;
  the package version does not choose the stored document contract.
- Adds canonical HTML import and Data View projection through the shared document
  model, preserving document meaning and host-owned authorization boundaries.
- Includes the current rich content-edit and SourceBundle serialization fixes.

## 0.6.1

- Exposes `RelayMark.project_manifest/2` as the canonical public manifest
  projection API so Relay hosts do not maintain drifting local projectors.
- Recommends that Elixir consumers track the latest published Hex release.
  Until the deliberate 1.0 boundary, compatible releases advance only the
  patch component on the `0.6.x` line.
- Implements the portable `0.6.0-draft` conformance contract.

## 0.6.0

- Updates JSV to 0.22 and removes the arbitrary major-version ceiling. The
  adapter lockfile records the tested release while deliberate updates may
  select any newer stable JSV version.
- Implements the portable `0.6.0-draft` contract while preserving valid
  pre-1.0 document meaning and public Elixir adapter source compatibility.
- Implements portable `0.6.0-draft` Agent Paper binding-manifest and semantic
  layer-composition values, validation, and shared fixture coverage.

- Documents independent `elixir-X.Y.Z` source tags and compatible pre-1.0
  consumer ranges. The Hex version no longer needs to match a Git/Swift release
  number; portable compatibility is identified by the conformance-suite
  version.

## 0.5.3

- Publishes the unchanged portable RelayMark 0.5 contract alongside the Swift
  package's Apple OS 26.5 compatibility release.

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

- Adds the normative `relaymark.agent_answer` profile for bounded answered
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

- Adds the portable `relaymark.scripture_release` resource profile.
- Adds lossless `relaymark.scripture_span` evidence selectors with
  chapter-or-section coordinates and string verse labels.
- Projects immutable Scripture release identity and provenance through existing
  `relay.evidence_ref` manifest sources.
- Adds matching Swift and Elixir typed adapters plus one shared AST/manifest
  conformance fixture.

Existing AST and manifest documents remain version 1. Existing generic resources
and evidence references retain their 0.3 behavior.
