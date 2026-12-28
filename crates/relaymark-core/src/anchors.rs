//! Anchors for ink and comments: one contract for both. The rules are in
//! `spec/relaymark/annotations/README.md` and the shared cases in
//! `spec/relaymark/annotations/anchors-v1.json`. Mirrors the reference
//! runtime's `anchors.js`. Nothing here authorizes, stores or fetches
//! anything, and nothing here runs Yjs: a host resolves the anchor's Yjs range
//! first and passes the two places it found.

use std::cmp::Ordering;
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

use regex::Regex;
use serde_json::{Map, Value, json};

use crate::{Error, Result, json as js};

const CONTEXT_UNITS: usize = 32;
const QUOTE_UNITS: usize = 8192;
/// The least quoted text and context that identifies a passage in another block.
const EVIDENCE_UNITS: usize = 32;

/// `[block index, UTF-16 offset]`.
type Place = (usize, usize);

#[derive(Clone, Copy)]
struct Range {
    start: Place,
    end: Place,
}

/// Every identified block of a canonical document in reading order:
/// `[{id, text}]`. An offset into `text` is a ProseMirror parent offset.
pub(crate) fn blocks(document: &Value) -> Result<Value> {
    fn text_blocks() -> &'static HashSet<&'static str> {
        static NAMES: OnceLock<HashSet<&'static str>> = OnceLock::new();
        NAMES.get_or_init(|| {
            let nodes = crate::editor_schema()["nodes"].as_array().expect("schema nodes");
            nodes.iter().filter(|n| matches!(n["content"].as_str(), Some("inline*" | "text*"))).filter_map(|n| n["name"].as_str()).collect()
        })
    }
    fn visit(node: &Value, out: &mut Vec<Value>) {
        let content = node["content"].as_array().map(Vec::as_slice).unwrap_or_default();
        let text = text_blocks().contains(node["type"].as_str().unwrap_or_default());
        if let Some(id) = node["attrs"]["relaymarkId"].as_str() {
            let value = text.then(|| {
                content
                    .iter()
                    .map(|child| match child["type"].as_str() {
                        Some("text") => child["text"].as_str().unwrap_or_default(),
                        Some("hardBreak") => "\n",
                        _ => "\u{fffc}",
                    })
                    .collect::<String>()
            });
            out.push(json!({"id": id, "text": value}));
        }
        if !text {
            content.iter().for_each(|child| visit(child, out));
        }
    }
    let mut out = Vec::new();
    visit(&crate::document_to_prosemirror(document)?, &mut out);
    Ok(Value::Array(out))
}

/// `{source, blocks, start, end, range?}` to a text anchor.
pub(crate) fn capture(input: &Value) -> Result<Value> {
    let passage = Passage::new(&input["blocks"])?;
    let range = passage
        .tighten(passage.place(&input["start"])?, passage.place(&input["end"])?)
        .ok_or_else(|| Error::new("Select some text to anchor."))?;
    if passage.splits_character(range.start) || passage.splits_character(range.end) {
        return Err(Error::new("An anchor cannot split a character."));
    }
    let exact = passage.slice(range);
    if exact.len() > QUOTE_UNITS {
        return Err(Error::new(format!("Select at most {QUOTE_UNITS} characters, or anchor the block.")));
    }
    let quote = json!({"exact": string(&exact), "prefix": string(passage.prefix(range.start)), "suffix": string(passage.suffix(range.end))});
    let mut target = json!({"kind": "text", "start": passage.point(range.start), "end": passage.point(range.end), "quote": quote});
    if js::truthy(input.get("range")) {
        target["range"] = input["range"].clone();
    }
    Ok(json!({"type": "relaymark.anchor", "source": input["source"], "target": target}))
}

/// `{anchor, source, blocks, positions?}` to where the anchor is now:
/// `{state, by, reason, block_id, start, end, suggestion}`.
pub(crate) fn resolve(input: &Value) -> Result<Value> {
    let (anchor, source) = (&input["anchor"], &input["source"]);
    let target = &anchor["target"];
    let kind = target["kind"].as_str().unwrap_or_default();
    if anchor["type"] != "relaymark.anchor" || !["text", "block", "region"].contains(&kind) {
        return Err(Error::new("Unsupported anchor."));
    }
    let passage = Passage::new(&input["blocks"])?;
    let same = js::deep_equal(&anchor["source"], source);
    if kind != "text" {
        return Ok(resolve_whole(target, kind, &passage, same));
    }

    let quote = Quote::new(&target["quote"]);
    let (start_id, end_id) = (target["start"]["block_id"].as_str().unwrap_or_default(), target["end"]["block_id"].as_str().unwrap_or_default());
    let known = [start_id, end_id].into_iter().find(|id| passage.index.contains_key(id));
    if !same {
        let related = anchor["source"]["kind"] == source["kind"] && anchor["source"]["id"] == source["id"];
        return Ok(answer(json!({
            "state": "detached", "reason": "source_changed",
            "block_id": known.filter(|_| related), "suggestion": if related { passage.suggest(&quote) } else { Value::Null },
        })));
    }

    // A fixed edition never moves, so its stored places are its live ones.
    let live = if source["kind"] == "edition" { target } else { &input["positions"] };
    let range = if js::truthy(live.get("start")) && js::truthy(live.get("end")) {
        passage.tighten(passage.place(&live["start"])?, passage.place(&live["end"])?)
    } else {
        None
    };
    if let Some(range) = range {
        let start = passage.point(range.start);
        let mut found = json!({"block_id": start["block_id"], "start": start, "end": passage.point(range.end)});
        let (key, value, state) = if passage.slice(range) == quote.exact && passage.same_edges(range, &quote) {
            ("by", "position", "attached")
        } else {
            ("reason", "text_changed", "changed")
        };
        found[key] = value.into();
        found["state"] = state.into();
        return Ok(answer(found));
    }

    // The words left that place. Only the same words between the same neighbours count as the same passage.
    let matches: Vec<Range> = passage.find(&quote.exact).into_iter().filter(|m| passage.same_context(*m, &quote)).collect();
    let in_block: Vec<Range> = matches.iter().copied().filter(|m| passage.blocks[m.start.0].id == start_id && passage.blocks[m.end.0].id == end_id).collect();
    let enough = quote.prefix.len() + quote.exact.len() + quote.suffix.len() >= EVIDENCE_UNITS;
    let moved = match (in_block.as_slice(), matches.as_slice()) {
        ([only], _) => Some((*only, "block")),
        ([], [only]) if enough => Some((*only, "quote")),
        _ => None,
    };
    if let Some((range, by)) = moved {
        let start = passage.point(range.start);
        return Ok(answer(json!({"state": "attached", "by": by, "block_id": start["block_id"], "start": start, "end": passage.point(range.end)})));
    }
    let reason = if passage.index.contains_key(start_id) { "text_missing" } else { "block_missing" };
    Ok(answer(json!({"state": "detached", "reason": reason, "block_id": known, "suggestion": passage.suggest(&quote)})))
}

fn resolve_whole(target: &Value, kind: &str, passage: &Passage, same: bool) -> Value {
    let block = target["block_id"].as_str().and_then(|id| passage.index.get(id)).map(|at| &passage.blocks[*at]);
    let block_id = block.map(|b| b.id);
    if !same {
        return answer(json!({"state": "detached", "reason": "source_changed", "block_id": block_id}));
    }
    match block {
        None => answer(json!({"state": "detached", "reason": "block_missing"})),
        Some(block) if kind == "region" && target["content"] != *block.content => {
            answer(json!({"state": "changed", "reason": "content_changed", "block_id": block_id}))
        }
        Some(_) => answer(json!({"state": "attached", "by": "block", "block_id": block_id})),
    }
}

fn answer(fields: Value) -> Value {
    let mut out = Map::new();
    for key in ["state", "by", "reason", "block_id", "start", "end", "suggestion"] {
        out.insert(key.into(), fields[key].clone());
    }
    Value::Object(out)
}

/// `{blocks, annotations: [{id, order?, resolution}]}` to the one reading
/// order: `{items: [{block_id, annotation_ids}], unattached}`.
pub(crate) fn order(input: &Value) -> Result<Value> {
    let passage = Passage::new(&input["blocks"])?;
    let annotations = input["annotations"].as_array().ok_or_else(|| Error::new("Annotations must be a list."))?;
    let mut keyed: Vec<((usize, bool, u64, f64), Vec<u16>, &Value)> = annotations
        .iter()
        .map(|item| {
            let resolution = &item["resolution"];
            let at = resolution["block_id"].as_str().and_then(|id| passage.index.get(id)).copied().unwrap_or(usize::MAX);
            let key = (at, resolution["state"] == "detached", resolution["start"]["offset"].as_u64().unwrap_or(0), item["order"].as_f64().unwrap_or(0.0));
            (key, item["id"].as_str().unwrap_or_default().encode_utf16().collect(), &item["id"])
        })
        .collect();
    keyed.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(Ordering::Equal).then_with(|| a.1.cmp(&b.1)));
    let mut items: Vec<(usize, Vec<&Value>)> = Vec::new();
    let mut unattached = Vec::new();
    for (key, _, id) in keyed {
        match items.last_mut() {
            _ if key.0 == usize::MAX => unattached.push(id),
            Some((at, ids)) if *at == key.0 => ids.push(id),
            _ => items.push((key.0, vec![id])),
        }
    }
    let items: Vec<Value> = items.into_iter().map(|(at, ids)| json!({"block_id": passage.blocks[at].id, "annotation_ids": ids})).collect();
    Ok(json!({"items": items, "unattached": unattached}))
}

/// `{state, captured, current}` to `{placement: "over" | "beside", scale}`.
/// Each layout is `{basis, size, lines: [{x, y, width, height}]}` as the
/// platform's own text layout reports it.
pub(crate) fn place_drawing(input: &Value) -> Result<Value> {
    let layout = |key: &str| -> Result<(String, f64, Vec<Value>)> {
        let value = &input[key];
        let basis = value["basis"].as_str().filter(|b| ["text", "box"].contains(b));
        let size = value["size"].as_f64().filter(|s| *s > 0.0);
        let lines = value["lines"].as_array().filter(|l| !l.is_empty());
        match (basis, size, lines) {
            (Some(basis), Some(size), Some(lines)) => Ok((basis.to_owned(), size, lines.clone())),
            _ => Err(Error::new("Invalid drawing layout.")),
        }
    };
    let (captured, current) = (layout("captured")?, layout("current")?);
    let scale = current.1 / captured.1;
    let tolerance = if current.0 == "text" { 0.5 } else { 0.02 } * current.1;
    let number = |line: &Value, key: &str| line[key].as_f64().unwrap_or(f64::NAN);
    let fits = input["state"] == "attached"
        && captured.0 == current.0
        && captured.2.len() == current.2.len()
        && captured.2.iter().zip(&current.2).all(|(was, now)| {
            ["x", "y", "width", "height"].iter().all(|key| (number(now, key) - number(was, key) * scale).abs() <= tolerance)
        });
    Ok(json!({"placement": if fits { "over" } else { "beside" }, "scale": scale}))
}

fn string(units: &[u16]) -> String {
    String::from_utf16_lossy(units)
}

struct Quote {
    exact: Vec<u16>,
    prefix: Vec<u16>,
    suffix: Vec<u16>,
}

impl Quote {
    fn new(value: &Value) -> Self {
        let units = |key: &str| value[key].as_str().unwrap_or_default().encode_utf16().collect();
        Self { exact: units("exact"), prefix: units("prefix"), suffix: units("suffix") }
    }
}

/// Whether two neighbouring texts meet inside one word or one character.
fn joined(before: &[u16], after: &[u16]) -> bool {
    static WORD: OnceLock<Regex> = OnceLock::new();
    static UNSPACED: OnceLock<Regex> = OnceLock::new();
    static EXTENDS: OnceLock<Regex> = OnceLock::new();
    let word = WORD.get_or_init(|| Regex::new(r"^[\p{L}\p{M}\p{N}]").expect("regex"));
    // Scripts written without spaces between words: letters side by side say nothing about one word.
    let unspaced = UNSPACED.get_or_init(|| {
        Regex::new(r"^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]").expect("regex")
    });
    let extends = EXTENDS.get_or_init(|| Regex::new(r"^[\p{M}\x{200d}\x{1f3fb}-\x{1f3ff}]").expect("regex"));
    // At most one surrogate pair is needed on each side.
    let (Some(last), Some(first)) = (string(&before[before.len().saturating_sub(2)..]).pop(), string(&after[..after.len().min(2)]).chars().next()) else {
        return false;
    };
    let (last, first) = (last.to_string(), first.to_string());
    if extends.is_match(&first) || last == "\u{200d}" {
        return true;
    }
    [&last, &first].into_iter().all(|side| word.is_match(side) && !unspaced.is_match(side))
}

struct Block<'a> {
    id: &'a str,
    text: Option<Vec<u16>>,
    content: &'a Value,
}

/// The document's text as places, in UTF-16 units.
struct Passage<'a> {
    blocks: Vec<Block<'a>>,
    index: HashMap<&'a str, usize>,
}

impl<'a> Passage<'a> {
    fn new(blocks: &'a Value) -> Result<Self> {
        let blocks: Vec<Block> = blocks
            .as_array()
            .ok_or_else(|| Error::new("Anchor blocks must be a list."))?
            .iter()
            .map(|b| Block { id: b["id"].as_str().unwrap_or_default(), text: b["text"].as_str().map(|t| t.encode_utf16().collect()), content: &b["content"] })
            .collect();
        let index = blocks.iter().enumerate().map(|(at, block)| (block.id, at)).collect();
        Ok(Self { blocks, index })
    }

    fn text(&self, at: usize) -> &[u16] {
        self.blocks[at].text.as_deref().unwrap_or_default()
    }

    fn place(&self, point: &Value) -> Result<Place> {
        let at = point["block_id"].as_str().and_then(|id| self.index.get(id)).copied().filter(|at| self.blocks[*at].text.is_some());
        let offset = point["offset"].as_u64().and_then(|offset| usize::try_from(offset).ok());
        match (at, offset) {
            (Some(at), Some(offset)) if offset <= self.text(at).len() => Ok((at, offset)),
            _ => Err(Error::new("An anchor position must be inside a text block.")),
        }
    }

    fn point(&self, (at, offset): Place) -> Value {
        json!({"block_id": self.blocks[at].id, "offset": offset})
    }

    /// The range without empty ends in neighbouring blocks, or `None` when it holds nothing.
    fn tighten(&self, (mut first, mut from): Place, (mut last, mut to): Place) -> Option<Range> {
        while first < last && from == self.text(first).len() {
            (first, from) = (first + 1, 0);
        }
        while last > first && to == 0 {
            last -= 1;
            to = self.text(last).len();
        }
        (first < last || (first == last && from < to)).then_some(Range { start: (first, from), end: (last, to) })
    }

    fn slice(&self, Range { start: (first, from), end: (last, to) }: Range) -> Vec<u16> {
        if first == last {
            return self.text(first)[from..to].to_vec();
        }
        let mut out = self.text(first)[from..].to_vec();
        for block in &self.blocks[first + 1..last] {
            if let Some(text) = &block.text {
                out.push(u16::from(b'\n'));
                out.extend(text);
            }
        }
        out.push(u16::from(b'\n'));
        out.extend(&self.text(last)[..to]);
        out
    }

    fn splits_character(&self, (at, offset): Place) -> bool {
        let text = self.text(at);
        offset > 0 && offset < text.len() && (0xd800..=0xdbff).contains(&text[offset - 1]) && (0xdc00..=0xdfff).contains(&text[offset])
    }

    fn prefix(&self, (at, offset): Place) -> &[u16] {
        let from = offset.saturating_sub(CONTEXT_UNITS);
        &self.text(at)[from + usize::from(self.splits_character((at, from)))..offset]
    }

    fn suffix(&self, (at, offset): Place) -> &[u16] {
        let to = (offset + CONTEXT_UNITS).min(self.text(at).len());
        &self.text(at)[offset..to - usize::from(self.splits_character((at, to)))]
    }

    fn same_context(&self, range: Range, quote: &Quote) -> bool {
        self.prefix(range.start) == quote.prefix && self.suffix(range.end) == quote.suffix
    }

    /// Whether the words still begin and end where a word did: Jane is not Janet.
    fn same_edges(&self, range: Range, quote: &Quote) -> bool {
        joined(self.prefix(range.start), &quote.exact) == joined(&quote.prefix, &quote.exact)
            && joined(&quote.exact, self.suffix(range.end)) == joined(&quote.exact, &quote.suffix)
    }

    fn find(&self, exact: &[u16]) -> Vec<Range> {
        let mut texts: Vec<(usize, usize, usize)> = Vec::new();
        let mut whole: Vec<u16> = Vec::new();
        for (at, block) in self.blocks.iter().enumerate() {
            let Some(text) = &block.text else { continue };
            if !texts.is_empty() {
                whole.push(u16::from(b'\n'));
            }
            texts.push((at, whole.len(), whole.len() + text.len()));
            whole.extend(text);
        }
        let mut matches = Vec::new();
        let mut cursor = 0;
        let Some(head) = exact.first() else { return matches };
        for (from, window) in whole.windows(exact.len()).enumerate() {
            if window[0] != *head || window != exact {
                continue;
            }
            let to = from + exact.len();
            while texts[cursor].2 < from {
                cursor += 1;
            }
            let mut end = cursor;
            while texts[end].2 < to {
                end += 1;
            }
            let (first, last) = (texts[cursor], texts[end]);
            if from < first.2 && to > last.1 {
                matches.push(Range { start: (first.0, from - first.1), end: (last.0, to - last.1) });
            }
        }
        matches
    }

    /// One place a person could reattach the quote to, or null: never several, never applied for them.
    fn suggest(&self, quote: &Quote) -> Value {
        let matches: Vec<Range> = self.find(&quote.exact).into_iter().filter(|m| self.same_edges(*m, quote)).collect();
        let close: Vec<&Range> = matches.iter().filter(|m| self.same_context(**m, quote)).collect();
        let only = match (close.as_slice(), matches.as_slice()) {
            ([only], _) => *only,
            (_, [only]) => only,
            _ => return Value::Null,
        };
        json!({"start": self.point(only.start), "end": self.point(only.end)})
    }
}
