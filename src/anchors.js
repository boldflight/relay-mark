// Anchors for ink and comments: one contract for both. The rules are in
// spec/relaymark/annotations/README.md and the shared cases in
// spec/relaymark/annotations/anchors-v1.json. Mirrors relaymark-core
// `anchors.rs`. Nothing here authorizes, stores or fetches anything, and
// nothing here runs Yjs: a host resolves the anchor's Yjs range first and
// passes the two places it found.

import { equalCanonicalJSON } from "./canonical-json.js";
import { relayMarkToProseMirror } from "./document-adapter.js";
import { canonicalEditorSchema } from "./editor-schema.js";

const contextUnits = 32;
const quoteUnits = 8192;
/** The least quoted text and context that identifies a passage in another block. */
const evidenceUnits = 32;
const textBlocks = new Set(canonicalEditorSchema.nodes.filter(({ content }) => content === "inline*" || content === "text*").map(({ name }) => name));

/** Every identified block of a canonical document in reading order:
 * `[{id, text}]`. An offset into `text` is a ProseMirror parent offset. */
export function anchorBlocks(document) {
  const blocks = [];
  const visit = (node) => {
    const id = node.attrs?.relaymarkId;
    const text = textBlocks.has(node.type);
    if (id) blocks.push({ id, text: text ? (node.content || []).map(inlineText).join("") : null });
    if (!text) for (const child of node.content || []) visit(child);
  };
  visit(relayMarkToProseMirror(document));
  return blocks;
}

function inlineText(node) {
  if (node.type === "text") return node.text;
  return node.type === "hardBreak" ? "\n" : "\ufffc";
}

/** `{source, blocks, start, end, range?}` to a text anchor. */
export function captureAnchor({ source, blocks, start, end, range }) {
  const passage = new Passage(blocks);
  const place = passage.tighten(passage.place(start), passage.place(end));
  if (!place) throw new Error("Select some text to anchor.");
  if (passage.splitsCharacter(place.start) || passage.splitsCharacter(place.end)) throw new Error("An anchor cannot split a character.");
  const exact = passage.slice(place);
  if (exact.length > quoteUnits) throw new Error(`Select at most ${quoteUnits} characters, or anchor the block.`);
  return {
    type: "relaymark.anchor",
    source,
    target: {
      kind: "text",
      start: passage.point(place.start),
      end: passage.point(place.end),
      quote: { exact, prefix: passage.prefix(place.start), suffix: passage.suffix(place.end) },
      ...(range ? { range } : {})
    }
  };
}

/** `{anchor, source, blocks, positions?}` to where the anchor is now:
 * `{state, by, reason, block_id, start, end, suggestion}`. */
export function resolveAnchor({ anchor, source, blocks, positions }) {
  const target = anchor?.target;
  if (anchor?.type !== "relaymark.anchor" || !["text", "block", "region"].includes(target?.kind)) throw new Error("Unsupported anchor.");
  const passage = new Passage(blocks);
  const same = equalCanonicalJSON(anchor.source, source);
  if (target.kind !== "text") return resolveWhole(target, passage, same);

  const { quote } = target;
  const known = [target.start.block_id, target.end.block_id].find((id) => passage.index.has(id)) ?? null;
  const related = anchor.source.kind === source.kind && anchor.source.id === source.id;
  if (!same) {
    return result({ state: "detached", reason: "source_changed", block_id: related ? known : null, suggestion: related ? passage.suggest(quote) : null });
  }

  // A fixed edition never moves, so its stored places are its live ones.
  const live = source.kind === "edition" ? target : positions;
  const place = live?.start && live?.end ? passage.tighten(passage.place(live.start), passage.place(live.end)) : null;
  if (place) {
    const found = { block_id: passage.point(place.start).block_id, start: passage.point(place.start), end: passage.point(place.end) };
    return passage.slice(place) === quote.exact && passage.sameEdges(place, quote)
      ? result({ state: "attached", by: "position", ...found })
      : result({ state: "changed", reason: "text_changed", ...found });
  }

  // The words left that place. Only the same words between the same neighbours count as the same passage.
  const matches = passage.find(quote.exact).filter((match) => passage.sameContext(match, quote));
  const inBlock = matches.filter(({ start, end }) => blocks[start[0]].id === target.start.block_id && blocks[end[0]].id === target.end.block_id);
  const enough = quote.prefix.length + quote.exact.length + quote.suffix.length >= evidenceUnits;
  const moved = inBlock.length === 1 ? inBlock[0] : inBlock.length === 0 && enough && matches.length === 1 ? matches[0] : null;
  if (moved) {
    const start = passage.point(moved.start);
    return result({ state: "attached", by: inBlock.length === 1 ? "block" : "quote", block_id: start.block_id, start, end: passage.point(moved.end) });
  }
  return result({
    state: "detached",
    reason: passage.index.has(target.start.block_id) ? "text_missing" : "block_missing",
    block_id: known,
    suggestion: passage.suggest(quote)
  });
}

function resolveWhole(target, passage, same) {
  const index = passage.index.get(target.block_id);
  const block_id = index === undefined ? null : target.block_id;
  if (!same) return result({ state: "detached", reason: "source_changed", block_id });
  if (block_id === null) return result({ state: "detached", reason: "block_missing" });
  if (target.kind === "region" && (target.content ?? null) !== (passage.blocks[index].content ?? null)) {
    return result({ state: "changed", reason: "content_changed", block_id });
  }
  return result({ state: "attached", by: "block", block_id });
}

function result(fields) {
  return { state: null, by: null, reason: null, block_id: null, start: null, end: null, suggestion: null, ...fields };
}

/** `{blocks, annotations: [{id, order?, resolution}]}` to the one reading
 * order: `{items: [{block_id, annotation_ids}], unattached}`. */
export function orderAnnotations({ blocks, annotations }) {
  const index = new Map(blocks.map(({ id }, at) => [id, at]));
  const keyed = annotations.map(({ id, order, resolution }) => ({
    id,
    key: [index.get(resolution.block_id) ?? Infinity, resolution.state === "detached" ? 1 : 0, resolution.start?.offset ?? 0, order ?? 0]
  }));
  keyed.sort((a, b) => {
    const at = a.key.findIndex((value, i) => value !== b.key[i]);
    return at >= 0 ? (a.key[at] < b.key[at] ? -1 : 1) : a.id < b.id ? -1 : a.id > b.id ? 1 : 0;
  });
  const items = [];
  const unattached = [];
  for (const { id, key } of keyed) {
    if (key[0] === Infinity) unattached.push(id);
    else if (items.at(-1)?.block_id === blocks[key[0]].id) items.at(-1).annotation_ids.push(id);
    else items.push({ block_id: blocks[key[0]].id, annotation_ids: [id] });
  }
  return { items, unattached };
}

/** `{state, captured, current}` to `{placement: "over" | "beside", scale}`.
 * Each layout is `{basis, size, lines: [{x, y, width, height}]}` as the
 * platform's own text layout reports it. */
export function placeDrawing({ state, captured, current }) {
  for (const layout of [captured, current]) {
    if (!["text", "box"].includes(layout?.basis) || !(layout.size > 0) || !Array.isArray(layout.lines) || !layout.lines.length) {
      throw new Error("Invalid drawing layout.");
    }
  }
  const scale = current.size / captured.size;
  const tolerance = (current.basis === "text" ? 0.5 : 0.02) * current.size;
  const fits = state === "attached" && captured.basis === current.basis && captured.lines.length === current.lines.length &&
    captured.lines.every((line, at) => ["x", "y", "width", "height"].every((key) => Math.abs(current.lines[at][key] - line[key] * scale) <= tolerance));
  return { placement: fits ? "over" : "beside", scale };
}

const wordEnd = /[\p{L}\p{M}\p{N}]$/u;
const wordStart = /^[\p{L}\p{M}\p{N}]/u;
// Scripts written without spaces between words: letters side by side say nothing about one word.
const unspacedEnd = /[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]$/u;
const unspacedStart = /^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]/u;
const extendsPrevious = /^[\p{M}\u{200d}\u{1f3fb}-\u{1f3ff}]/u;

/** Whether two neighbouring texts meet inside one word or one character. */
function joined(before, after) {
  if (!before || !after) return false;
  if (extendsPrevious.test(after) || before.endsWith("\u200d")) return true;
  return wordEnd.test(before) && wordStart.test(after) && !unspacedEnd.test(before) && !unspacedStart.test(after);
}

const high = (unit) => unit >= 0xd800 && unit <= 0xdbff;
const low = (unit) => unit >= 0xdc00 && unit <= 0xdfff;

/** The document's text as places `[block index, offset]`, in UTF-16 units. */
class Passage {
  constructor(blocks) {
    this.blocks = blocks;
    this.index = new Map(blocks.map(({ id }, at) => [id, at]));
  }

  place(point) {
    const at = this.index.get(point?.block_id);
    const text = at === undefined ? null : this.blocks[at].text;
    if (typeof text !== "string" || !Number.isInteger(point.offset) || point.offset < 0 || point.offset > text.length) {
      throw new Error("An anchor position must be inside a text block.");
    }
    return [at, point.offset];
  }

  point([at, offset]) {
    return { block_id: this.blocks[at].id, offset };
  }

  /** The range without empty ends in neighbouring blocks, or null when it holds nothing. */
  tighten(start, end) {
    let [first, from] = start;
    let [last, to] = end;
    while (first < last && (this.blocks[first].text === null || from === this.blocks[first].text.length)) { first += 1; from = 0; }
    while (last > first && (this.blocks[last].text === null || to === 0)) { last -= 1; to = this.blocks[last].text?.length ?? 0; }
    return first > last || (first === last && from >= to) ? null : { start: [first, from], end: [last, to] };
  }

  slice({ start: [first, from], end: [last, to] }) {
    if (first === last) return this.blocks[first].text.slice(from, to);
    const between = this.blocks.slice(first + 1, last).map(({ text }) => text).filter((text) => text !== null);
    return [this.blocks[first].text.slice(from), ...between, this.blocks[last].text.slice(0, to)].join("\n");
  }

  splitsCharacter([at, offset]) {
    const { text } = this.blocks[at];
    return high(text.charCodeAt(offset - 1)) && low(text.charCodeAt(offset));
  }

  prefix([at, offset]) {
    let from = Math.max(0, offset - contextUnits);
    if (this.splitsCharacter([at, from])) from += 1;
    return this.blocks[at].text.slice(from, offset);
  }

  suffix([at, offset]) {
    let to = Math.min(this.blocks[at].text.length, offset + contextUnits);
    if (this.splitsCharacter([at, to])) to -= 1;
    return this.blocks[at].text.slice(offset, to);
  }

  sameContext({ start, end }, quote) {
    return this.prefix(start) === quote.prefix && this.suffix(end) === quote.suffix;
  }

  /** Whether the words still begin and end where a word did: Jane is not Janet. */
  sameEdges({ start, end }, { exact, prefix, suffix }) {
    return joined(this.prefix(start), exact) === joined(prefix, exact) && joined(exact, this.suffix(end)) === joined(exact, suffix);
  }

  find(exact) {
    const texts = [];
    let length = 0;
    this.blocks.forEach(({ text }, at) => {
      if (text === null) return;
      texts.push({ at, from: length, to: length + text.length });
      length += text.length + 1;
    });
    const whole = texts.map(({ at }) => this.blocks[at].text).join("\n");
    const matches = [];
    let cursor = 0;
    for (let from = whole.indexOf(exact); from >= 0; from = whole.indexOf(exact, from + 1)) {
      const to = from + exact.length;
      while (texts[cursor].to < from) cursor += 1;
      const first = texts[cursor];
      let end = cursor;
      while (texts[end].to < to) end += 1;
      const last = texts[end];
      if (from < first.to && to > last.from) matches.push({ start: [first.at, from - first.from], end: [last.at, to - last.from] });
    }
    return matches;
  }

  /** One place a person could reattach the quote to, or null: never several, never applied for them. */
  suggest(quote) {
    const matches = this.find(quote.exact).filter((match) => this.sameEdges(match, quote));
    const close = matches.filter((match) => this.sameContext(match, quote));
    const only = close.length === 1 ? close[0] : matches.length === 1 ? matches[0] : null;
    return only && { start: this.point(only.start), end: this.point(only.end) };
  }
}
