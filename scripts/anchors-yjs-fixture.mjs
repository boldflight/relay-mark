// Regenerates spec/relaymark/annotations/anchors-yjs-v1.json: real Yjs edits
// under one anchor, from this device and another. The expected resolutions are
// written by hand here; only the binary updates and Yjs positions are generated.
import { writeFile } from "node:fs/promises";
import * as Y from "yjs";
import { captureAnchor } from "../src/anchors.js";

const base64 = (bytes) => Buffer.from(bytes).toString("base64");
const source = { kind: "document", id: "note-1", incarnation: "one", schema: "relaymark-prosemirror", root: "default" };
const p1 = "b11111111111141118111111111111111";
const p2 = "b22222222222242228222222222222222";
const p3 = "b33333333333343338333333333333333";

function paragraph(id, text) {
  const element = new Y.XmlElement("paragraph");
  element.setAttribute("relaymarkId", id);
  element.insert(0, [new Y.XmlText(text)]);
  return element;
}

function document(clientID, update) {
  const doc = new Y.Doc();
  doc.clientID = clientID;
  if (update) Y.applyUpdate(doc, update);
  return doc;
}

const seedDoc = document(1);
seedDoc.transact(() => seedDoc.getXmlFragment("default").insert(0, [
  paragraph(p1, "Please call Jane today."),
  paragraph(p2, "Bring the travel plan.")
]));
const seed = Y.encodeStateAsUpdate(seedDoc);
const words = seedDoc.getXmlFragment("default").get(0).get(0);
// The start holds to the first marked character and the end to the last, so text typed at either edge stays outside.
const position = (index, association) => base64(Y.encodeRelativePosition(Y.createRelativePositionFromTypeIndex(words, index, association)));
const anchor = captureAnchor({
  source,
  blocks: [{ id: p1, text: "Please call Jane today." }, { id: p2, text: "Bring the travel plan." }],
  start: { block_id: p1, offset: 12 },
  end: { block_id: p1, offset: 16 },
  range: { version: 1, anchor: position(12, 0), head: position(16, -1) }
});

const none = { state: null, by: null, reason: null, block_id: null, start: null, end: null, suggestion: null };
const range = (id, start, end) => ({ start: { block_id: id, offset: start }, end: { block_id: id, offset: end } });
const attached = (by, id, start, end) => ({ ...none, state: "attached", by, block_id: id, ...range(id, start, end) });
const changed = (id, start, end) => ({ ...none, state: "changed", reason: "text_changed", block_id: id, ...range(id, start, end) });
const detached = (reason, id, suggestion = null) => ({ ...none, state: "detached", reason, block_id: id, suggestion });

/** Each edit is one peer's transaction on the seed, made without seeing the others. */
function editCase(name, edits, blocks, expected) {
  const updates = edits.map((edit, index) => {
    const doc = document(10 + index, seed);
    const before = Y.encodeStateVector(doc);
    const root = doc.getXmlFragment("default");
    doc.transact(() => edit(root, root.get(0).get(0)));
    return base64(Y.encodeStateAsUpdate(doc, before));
  });
  return { name, updates, blocks: blocks.map(([id, text]) => ({ id, text })), expected };
}

const plan = [p2, "Bring the travel plan."];
const cases = [
  editCase("Nothing changed", [], [[p1, "Please call Jane today."], plan], attached("position", p1, 12, 16)),
  editCase("Insert before", [(_, text) => text.insert(0, "Today: ")], [[p1, "Today: Please call Jane today."], plan], attached("position", p1, 19, 23)),
  editCase("Insert at both edges", [(_, text) => { text.insert(16, " Doe"); text.insert(12, "Dr "); }], [[p1, "Please call Dr Jane Doe today."], plan], attached("position", p1, 15, 19)),
  editCase("Insert inside", [(_, text) => text.insert(14, "-")], [[p1, "Please call Ja-ne today."], plan], changed(p1, 12, 17)),
  editCase("Delete part", [(_, text) => text.delete(14, 2)], [[p1, "Please call Ja today."], plan], changed(p1, 12, 14)),
  editCase("Delete all", [(_, text) => text.delete(12, 4)], [[p1, "Please call  today."], plan], detached("text_missing", p1)),
  editCase("Replace all: new words in the same place are not the marked ones", [(_, text) => { text.delete(12, 4); text.insert(12, "June"); }], [[p1, "Please call June today."], plan], detached("text_missing", p1)),
  editCase("Format only", [(_, text) => text.format(12, 4, { bold: true })], [[p1, "Please call Jane today."], plan], attached("position", p1, 12, 16)),
  editCase("Two people edit around the mark at once", [(_, text) => text.insert(0, "Hi. "), (_, text) => text.insert(16, " Doe")], [[p1, "Hi. Please call Jane Doe today."], plan], attached("position", p1, 16, 20)),
  editCase("One person edits inside while another deletes the words", [(_, text) => text.insert(14, "-"), (_, text) => text.delete(12, 4)], [[p1, "Please call - today."], plan], changed(p1, 12, 13)),
  editCase("Move the block: the editor deletes it and inserts it again with its identity", [(root) => { root.delete(0, 1); root.insert(1, [paragraph(p1, "Please call Jane today.")]); }], [plan, [p1, "Please call Jane today."]], attached("block", p1, 12, 16)),
  editCase("Move the block while another person edits the old copy: that edit is lost by the move, not by the mark", [(root) => { root.delete(0, 1); root.insert(1, [paragraph(p1, "Please call Jane today.")]); }, (_, text) => text.insert(0, "Hi. ")], [plan, [p1, "Please call Jane today."]], attached("block", p1, 12, 16)),
  editCase("Delete the block", [(root) => root.delete(0, 1)], [plan], detached("block_missing", null)),
  editCase("Split the block before the mark: the words move to a new block and a person confirms", [(root, text) => { text.delete(12, 11); root.insert(1, [paragraph(p3, "Jane today.")]); }], [[p1, "Please call "], [p3, "Jane today."], plan], detached("text_missing", p1, range(p3, 0, 4)))
];

await writeFile(new URL("../spec/relaymark/annotations/anchors-yjs-v1.json", import.meta.url), `${JSON.stringify({
  fixture_version: 1,
  description: "Real Yjs edits under one anchor. Apply seed, then updates in any order; read blocks; resolve anchor.target.range with Yjs; then resolve_anchor answers expected. Generated by scripts/anchors-yjs-fixture.mjs.",
  source,
  root: "default",
  seed: base64(seed),
  anchor,
  cases
}, null, 2)}\n`);
