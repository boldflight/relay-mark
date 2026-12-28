import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as Y from "yjs";
import { anchorBlocks, resolveAnchor } from "../src/anchors.js";
import { snapshotToDocument } from "../src/document-snapshot.js";

const { source, seed, root, anchor, cases } = JSON.parse(readFileSync(new URL("../spec/relaymark/annotations/anchors-yjs-v1.json", import.meta.url), "utf8"));
const bytes = (encoded) => Buffer.from(encoded, "base64");
const units = (child) => (child instanceof Y.XmlText ? child.length : 1);

/** The replica as a canonical document, which refuses anything an editor would not have written. */
function documentOf(fragment) {
  const node = (child) => child instanceof Y.XmlText
    ? { kind: "text", delta: child.toDelta().map(({ insert, attributes }) => ({ insert, attributes: attributes ?? {} })) }
    : { kind: "element", name: child.nodeName, attributes: child.getAttributes(), children: child.toArray().map(node) };
  return snapshotToDocument({ kind: "fragment", children: fragment.toArray().map(node) });
}

/** The block and offset a Yjs relative position names now, or null when its text is gone. */
function place(doc, encoded) {
  const absolute = Y.createAbsolutePositionFromRelativePosition(Y.decodeRelativePosition(bytes(encoded)), doc, false);
  if (!absolute) return null;
  const { type, index } = absolute;
  const block = type instanceof Y.XmlText ? type.parent : type;
  const children = block.toArray();
  if (block._item?.deleted || type._item?.deleted) return null;
  const before = type === block ? children.slice(0, index) : children.slice(0, children.indexOf(type));
  return { block_id: block.getAttribute("relaymarkId"), offset: before.reduce((sum, child) => sum + units(child), 0) + (type === block ? 0 : index) };
}

for (const { name, updates, blocks, expected } of cases) {
  for (const order of [updates, [...updates].reverse()]) {
    test(`anchor over real Yjs edits: ${name}${order === updates ? "" : " (other order)"}`, () => {
      const doc = new Y.Doc();
      for (const update of [seed, ...order]) Y.applyUpdate(doc, bytes(update));
      const held = anchorBlocks(documentOf(doc.getXmlFragment(root)));
      assert.deepEqual(held, blocks);
      const { range } = anchor.target;
      const positions = { start: place(doc, range.anchor), end: place(doc, range.head) };
      assert.deepEqual(resolveAnchor({ anchor, source, blocks: held, positions }), expected);
      doc.destroy();
    });
  }
}
