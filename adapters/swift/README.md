# RelayMark Swift Adapter

Generic Swift value models for RelayMark AST and manifest JSON.

This adapter maps the Agent Paper RelayMark document to portable Swift values.
Native app screens and their headers, navigation, sheets, footers, previews,
and collection engines remain host UI outside Agent Paper.

Markdown and HTML conversion go through the packaged RelayMark engine
(`RelayMarkSourceCodec`, `RelayMarkContentEditCodec`), the same one web uses;
there is no second Swift Markdown parser. Host apps resolve entity identities
and choose their native editor and chip presentation.

The package builds with the latest stable Xcode and its bundled Swift toolchain and supports macOS, iOS,
and visionOS 27.2 or newer. Manifest models include generic inline-reference,
versioned-evidence, action-proposal lifecycle, research-claim, and
structured-comparison projections. The adapter validates and projects the
portable `relaymark.agent_answer.v1` profile, applies Scripture evidence rules
only from explicit host action context, and validates exact transported
AST/manifest byte pairs without adding product-specific UI or authorization.
The shared receipt binds the exact canonical answered and refused fixture
bytes. Host apps remain responsible for rendering, authorization, review
persistence, execution, and undo.

The `0.6.0-draft` value models also decode Agent Paper property-sheet and data-
view binding manifests, open renderer capability IDs, and portable semantic
layer roles/anchors/fallbacks. These are data-only values. `RelayMarkSwift`
does not depend on Relay Kit; a UI renderer may depend on both RelayMarkSwift
and Relay Kit without creating a reverse dependency.

`RelayMarkEditor` is the native editor for these papers: a session over one
RelayMark Yjs replica, TextKit 2 views for macOS and iOS, and the services
through which a host supplies persistence, images, rich paste, links and paper
controls. It imports no host module. Its session, editing APIs, command
catalog and task glyph value are `RelayMarkEditorCore`, which imports no UI
framework, so a host's headless session code can use them. See
[native editor architecture](../../docs/editor-architecture.md).

For durable action rows, `proposalID` is the generator/client identity and
`proposalRecordID` is the distinct host record address passed to an authorized
review or undo API. Neither field is an authorization credential.

```swift
let transport = try RelayMarkAgentAnswerValidator.validateTransport(
    documentJSON: documentData,
    manifestJSON: manifestData,
    context: .scriptureAsk
)
let answer = try transport.requireProjection()
```

```sh
swift test
```

Run that command from the repository root. The root manifest is both the
published Swift package and the focused adapter-development entry point.

This package is intentionally product-neutral. It does not execute Relay actions
or know about app UI, persistence, routes, local caches, or action queues.

### Reading long-form text

`RelayMarkReadingView` is the public read-only view for scripture and other
reference text. It needs no collaborative document.

```swift
let text = try RelayMarkReadingDocument(json, source: .edition(id: "psalm-23", revision: "1"))
@State var settings = RelayMarkReadingSettings(textSize: .large, palette: .sepia)  // Codable
@State var position = RelayMarkReadingPosition()

RelayMarkReadingView(text, settings: settings, position: position) { link in
    guard case .note(let note, let frame) = link else { return false }
    show(note, at: frame)
    return true
}

position.scroll(to: "PSA.23.3")       // a passage's name
position.top?.label                   // the passage at the top of the text
try text.anchor(for: passage)         // the anchor ink and comments use
```

Settings belong to the reader, never to the document. See
[Long-form and reference text](../../spec/relaymark/reading/README.md) for how a
document carries verses, poetry, notes, small capitals and red letters.

### Scratch replica completeness

`RelayMarkCollaborationDocument.integrationStatus()` exposes unresolved structure
and deletion dependencies separately. After restoring a checkpoint and applying
an ordered local suffix, require `isComplete` before treating the scratch document
as complete source. Applying updates successfully or comparing state vectors
does not cover pending delete sets. Ordinary replay keeps its existing behavior:
missing dependencies remain retained and settle when their updates arrive.

This additive adapter checks the bundled Yjs store representation and
fails closed if that representation changes. It establishes neither authorization,
authorship, server receipt coverage nor equality with current remote state. Hosts
still validate their own source frame, journal cuts and exact contribution IDs.

## License

Licensed under either of the Apache License, Version 2.0
([LICENSE-APACHE](../../LICENSE-APACHE)) or the MIT license
([LICENSE-MIT](../../LICENSE-MIT)), at your option. Portions are derived from
or bundle third-party software under their own licenses; see
[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md).
