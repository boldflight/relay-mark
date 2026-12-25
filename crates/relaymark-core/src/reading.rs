//! What a reader needs from long-form and reference text: its passages (a
//! verse, a clause, a numbered line) and its notes. The rules are in
//! `spec/relaymark/reading/README.md` and the shared cases in
//! `spec/relaymark/reading/long-form-v1.json`. Mirrors the reference runtime's
//! `reading-outline.js`.

use std::collections::HashMap;

use serde_json::{Value, json};

use crate::Result;

/// A canonical document to `{passages, notes}`, both in reading order.
pub(crate) fn outline(document: &Value) -> Result<Value> {
    let blocks = crate::anchors::blocks(document)?;
    let texts: HashMap<&str, (usize, Option<&str>)> =
        items(&blocks).iter().enumerate().filter_map(|(at, block)| Some((block["id"].as_str()?, (at, block["text"].as_str())))).collect();
    let doc = crate::document_to_prosemirror(document)?;
    Ok(json!({"passages": passages(&document["annotations"], &texts), "notes": notes(&doc, &texts)}))
}

type Texts<'a> = HashMap<&'a str, (usize, Option<&'a str>)>;

fn items(value: &Value) -> &[Value] {
    value.as_array().map(Vec::as_slice).unwrap_or_default()
}

fn passages(annotations: &Value, texts: &Texts) -> Value {
    let mut pieces: Vec<(usize, usize, &str, Option<&str>, Value)> = Vec::new();
    for annotation in items(annotations) {
        let (anchor, props) = (&annotation["anchor"], &annotation["props"]);
        let Some(name) = props["name"].as_str().filter(|name| !name.is_empty() && annotation["type"] == "passage") else { continue };
        let Some((id, &(at, Some(text)))) = anchor["block_id"].as_str().and_then(|id| Some((id, texts.get(id)?))) else { continue };
        let units: Vec<u16> = text.encode_utf16().collect();
        let offset = |key: &str, default: usize| anchor[key].as_u64().map_or(default, |value| value as usize);
        let (start, end) = (offset("start", 0), offset("end", units.len()));
        // Offsets that no longer fit their words are left out, never moved to a guess.
        if start >= end || end > units.len() || anchor["quote"].as_str().is_some_and(|quote| !quote.encode_utf16().eq(units[start..end].iter().copied())) {
            continue;
        }
        pieces.push((at, start, name, props["label"].as_str(), json!({"block_id": id, "start": start, "end": end})));
    }
    pieces.sort_by_key(|piece| (piece.0, piece.1));
    let mut found: Vec<(&str, Option<&str>, Vec<Value>)> = Vec::new();
    let mut index: HashMap<&str, usize> = HashMap::new();
    for (_, _, name, label, range) in pieces {
        let at = *index.entry(name).or_insert_with(|| {
            found.push((name, None, Vec::new()));
            found.len() - 1
        });
        found[at].1 = found[at].1.or(label);
        found[at].2.push(range);
    }
    found.into_iter().map(|(name, label, ranges)| json!({"name": name, "label": label, "ranges": ranges})).collect()
}

fn notes(doc: &Value, texts: &Texts) -> Value {
    fn call<'a>(node: &'a Value, callers: &mut HashMap<&'a str, &'a str>) {
        let marks = items(&node["marks"]);
        let href = marks.iter().find(|mark| mark["type"] == "link").and_then(|mark| mark["attrs"]["href"].as_str());
        if let (Some(name), Some(text)) = (href.and_then(|href| href.strip_prefix('#')), node["text"].as_str())
            && marks.iter().any(|mark| mark["type"] == "superscript")
        {
            callers.entry(name).or_insert(text);
        }
        items(&node["content"]).iter().for_each(|child| call(child, callers));
    }
    fn words<'a>(node: &'a Value, texts: &Texts<'a>, out: &mut Vec<&'a str>) {
        match node["attrs"]["relaymarkId"].as_str().and_then(|id| texts.get(id)) {
            Some(&(_, Some(text))) => out.push(text),
            _ => items(&node["content"]).iter().for_each(|child| words(child, texts, out)),
        }
    }
    fn visit<'a>(node: &'a Value, callers: &HashMap<&'a str, &'a str>, texts: &Texts<'a>, out: &mut Vec<Value>) {
        let children = items(&node["content"]);
        for (at, child) in children.iter().enumerate() {
            let name = child["attrs"]["name"].as_str().filter(|_| child["type"] == "relayAnchor");
            if let Some((name, label)) = name.and_then(|name| Some((name, callers.get(name)?))) {
                let rest = &children[at + 1..];
                let stop = rest.iter().position(|next| matches!(next["type"].as_str(), Some("relayAnchor" | "heading" | "horizontalRule")));
                let body = &rest[..stop.unwrap_or(rest.len())];
                let mut text = Vec::new();
                body.iter().for_each(|block| words(block, texts, &mut text));
                let ids: Vec<&str> = body.iter().filter_map(|block| block["attrs"]["relaymarkId"].as_str()).collect();
                out.push(json!({"name": name, "label": label, "block_ids": ids, "text": text.join("\n")}));
            }
            visit(child, callers, texts, out);
        }
    }
    let (mut callers, mut out) = (HashMap::new(), Vec::new());
    call(doc, &mut callers);
    visit(doc, &callers, texts, &mut out);
    Value::Array(out)
}
