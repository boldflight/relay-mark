// What a reader needs from long-form and reference text: its passages (a
// verse, a clause, a numbered line) and its notes. The rules are in
// spec/relaymark/reading/README.md and the shared cases in
// spec/relaymark/reading/long-form-v1.json. Mirrors relaymark-core `reading.rs`.

import { anchorBlocks } from "./anchors.js";
import { relayMarkToProseMirror } from "./document-adapter.js";

/** A canonical document to `{passages: [{name, label, ranges: [{block_id,
 * start, end}]}], notes: [{name, label, block_ids, text}]}`, both in reading order. */
export function readingOutline(document) {
  const blocks = anchorBlocks(document);
  return { passages: passages(document.annotations || [], blocks), notes: notes(relayMarkToProseMirror(document), blocks) };
}

function passages(annotations, blocks) {
  const places = new Map(blocks.map(({ id, text }, at) => [id, { at, text }]));
  const pieces = [];
  for (const { type, anchor, props } of annotations) {
    const place = places.get(anchor?.block_id);
    if (type !== "passage" || typeof props?.name !== "string" || !props.name || typeof place?.text !== "string") continue;
    const start = anchor.start ?? 0;
    const end = anchor.end ?? place.text.length;
    // Offsets that no longer fit their words are left out, never moved to a guess.
    if (start >= end || end > place.text.length || (anchor.quote !== undefined && place.text.slice(start, end) !== anchor.quote)) continue;
    pieces.push({ at: place.at, start, name: props.name, label: typeof props.label === "string" ? props.label : null, range: { block_id: anchor.block_id, start, end } });
  }
  pieces.sort((a, b) => a.at - b.at || a.start - b.start);
  const found = new Map();
  for (const { name, label, range } of pieces) {
    if (!found.has(name)) found.set(name, { name, label, ranges: [] });
    const passage = found.get(name);
    passage.label ??= label;
    passage.ranges.push(range);
  }
  return [...found.values()];
}

function notes(doc, blocks) {
  const callers = new Map();
  const texts = new Map(blocks.map(({ id, text }) => [id, text]));
  const call = (node) => {
    const href = node.marks?.find(({ type }) => type === "link")?.attrs.href;
    if (href?.startsWith("#") && node.marks.some(({ type }) => type === "superscript")) {
      const name = href.slice(1);
      if (!callers.has(name)) callers.set(name, node.text);
    }
    for (const child of node.content || []) call(child);
  };
  call(doc);
  const found = [];
  const visit = (node) => {
    const children = node.content || [];
    children.forEach((child, at) => {
      const name = child.type === "relayAnchor" ? child.attrs.name : null;
      if (name !== null && callers.has(name)) {
        const rest = children.slice(at + 1);
        const stop = rest.findIndex(({ type }) => ["relayAnchor", "heading", "horizontalRule"].includes(type));
        const body = stop < 0 ? rest : rest.slice(0, stop);
        found.push({ name, label: callers.get(name), block_ids: body.map(({ attrs }) => attrs?.relaymarkId).filter(Boolean), text: body.flatMap(words).join("\n") });
      }
      visit(child);
    });
  };
  const words = (node) => {
    const text = texts.get(node.attrs?.relaymarkId);
    return typeof text === "string" ? [text] : (node.content || []).flatMap(words);
  };
  visit(doc);
  return found;
}
