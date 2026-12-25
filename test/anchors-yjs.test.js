import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as Y from "yjs";
import { resolveAnchor } from "../src/anchors.js";

const { source, seed, root, anchor, cases } = JSON.parse(readFileSync(new URL("../spec/relaymark/annotations/anchors-yjs-v1.json", import.meta.url), "utf8"));
const bytes = (encoded) => Buffer.from(encoded, "base64");
const units = (child) => (child instanceof Y.XmlText ? child.length : 1);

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
      const held = doc.getXmlFragment(root).toArray().map((block) => ({
        id: block.getAttribute("relaymarkId"),
        text: block.toArray().map((child) => child.toDelta().map(({ insert }) => insert).join("")).join("")
      }));
      assert.deepEqual(held, blocks);
      const { range } = anchor.target;
      const positions = { start: place(doc, range.anchor), end: place(doc, range.head) };
      assert.deepEqual(resolveAnchor({ anchor, source, blocks: held, positions }), expected);
      doc.destroy();
    });
  }
}
