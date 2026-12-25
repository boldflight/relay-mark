//! Deterministic layer composition over already-authorized contributions, and
//! renderer capability negotiation. Neither authorizes anything.

use std::cmp::Ordering;
use std::collections::HashSet;

use serde_json::{Value, json};

use crate::json::{self, locale_compare};
use crate::node_kind::is_block_node;
use crate::registry::directive_for_type;

fn diagnostic(level: &str, code: &str, message: String) -> Value {
    json!({"level": level, "code": code, "message": message})
}

fn rank_then_id(left: &Value, right: &Value) -> Ordering {
    let rank = |v: &Value| v.get("rank").and_then(Value::as_f64).filter(|r| *r != 0.0).unwrap_or(0.0);
    let id = |v: &Value| match v.get("id") {
        Some(value) if json::truthy(Some(value)) => match value {
            Value::String(text) => text.clone(),
            other => json::stringify(other),
        },
        _ => String::new(),
    };
    let difference = rank(left) - rank(right);
    if difference != 0.0 && !difference.is_nan() {
        return if difference < 0.0 { Ordering::Less } else { Ordering::Greater };
    }
    locale_compare(&id(left), &id(right))
}

fn label(value: Option<&Value>) -> String {
    match value {
        Some(Value::String(text)) if !text.is_empty() => text.clone(),
        Some(other) if json::truthy(Some(other)) => json::stringify(other),
        _ => "unknown".into(),
    }
}

struct Entry {
    contribution: Value,
    /// `(kind, anchor block id, anchor state, fallback)`; `None` for an ordinary or slotted item.
    relative: Option<(String, Option<Value>, String, String)>,
    before: Vec<usize>,
    after: Vec<usize>,
    placed: bool,
}

/// `composeLayerContributions(layers)` → `{type, items, diagnostics}`.
///
/// Contributions are ordered once, by layer then item. Contributions attached
/// to one block keep that order on either side of it, so A then B placed after
/// a paragraph read paragraph, A, B, whichever layer brought the paragraph.
pub fn compose_layers(layers: &Value) -> Value {
    let mut diagnostics = Vec::new();
    let mut entries: Vec<Entry> = Vec::new();
    let mut ordered: Vec<&Value> = layers.as_array().map(|l| l.iter().collect()).unwrap_or_default();
    ordered.sort_by(|a, b| rank_then_id(a, b));
    for layer in ordered {
        let role = layer.get("role").and_then(Value::as_str).unwrap_or_default();
        if !["authored", "source", "generated", "discussion", "ink"].contains(&role) {
            diagnostics.push(diagnostic("error", "relaymark.layer.role", format!("Layer '{}' has an unsupported semantic role.", label(layer.get("id")))));
            continue;
        }
        let mut layer_items: Vec<&Value> = layer.get("items").and_then(Value::as_array).map(|i| i.iter().collect()).unwrap_or_default();
        layer_items.sort_by(|a, b| rank_then_id(a, b));
        for item in layer_items {
            let block = item.get("block").unwrap_or(&Value::Null);
            if !is_block_node(block) {
                diagnostics.push(diagnostic(
                    "error",
                    "relaymark.layer.block",
                    format!("Layer item '{}' must contain one RelayMark block.", label(item.get("id"))),
                ));
                continue;
            }
            let mut contribution = serde_json::Map::new();
            for (key, value) in [("layer_id", layer.get("id")), ("layer_role", layer.get("role")), ("item_id", item.get("id")), ("block", Some(block))] {
                if let Some(value) = value {
                    contribution.insert(key.into(), value.clone());
                }
            }
            let placement = item.get("placement").filter(|p| json::truthy(Some(p)));
            let relative = match placement.filter(|p| p.get("kind").and_then(Value::as_str) != Some("slot")) {
                None => None,
                Some(placement) => {
                    let kind = placement.get("kind").and_then(Value::as_str).unwrap_or_default();
                    let state = placement.get("anchor_state").map_or(Some("present"), Value::as_str).unwrap_or("");
                    let fallback = placement.get("fallback").map_or(Some("unresolved"), Value::as_str).unwrap_or("");
                    if !["before", "after"].contains(&kind)
                        || !["present", "absent", "stale", "undisclosed"].contains(&state)
                        || !["append_to_layer", "omit", "unresolved"].contains(&fallback)
                    {
                        diagnostics.push(diagnostic(
                            "error",
                            "relaymark.layer.placement",
                            format!("Layer item '{}' has invalid placement metadata.", label(item.get("id"))),
                        ));
                        continue;
                    }
                    let target = placement.get("anchor").and_then(|a| a.get("block_id")).cloned();
                    Some((kind.to_owned(), target, state.to_owned(), fallback.to_owned()))
                }
            };
            entries.push(Entry { contribution: Value::Object(contribution), relative, before: Vec::new(), after: Vec::new(), placed: false });
        }
    }

    let mut attached = vec![false; entries.len()];
    for at in 0..entries.len() {
        let Some((kind, Some(block_id), state, _)) = &entries[at].relative else { continue };
        if state != "present" {
            continue;
        }
        let target = entries.iter().position(|entry| entry.contribution["block"].get("id") == Some(block_id));
        let before = kind == "before";
        if let Some(target) = target.filter(|target| *target != at) {
            attached[at] = true;
            if before { entries[target].before.push(at) } else { entries[target].after.push(at) }
        }
    }
    let mut items: Vec<Value> = Vec::new();
    for at in 0..entries.len() {
        if entries[at].relative.is_none() {
            items.extend(with_attached(&mut entries, at));
        }
    }
    // What is left has no target here, or is attached to something that has none.
    for unattached_only in [true, false] {
        for at in 0..entries.len() {
            if !entries[at].placed && !(unattached_only && attached[at]) {
                apply_fallback(&mut items, &mut entries, at, &mut diagnostics);
            }
        }
    }
    json!({"type": "relaymark.composed_paper", "items": items, "diagnostics": diagnostics})
}

/// A contribution between everything attached to it, as one run.
fn with_attached(entries: &mut [Entry], root: usize) -> Vec<Value> {
    let mut run = Vec::new();
    let mut pending = vec![root];
    while let Some(at) = pending.pop() {
        if entries[at].placed {
            run.push(entries[at].contribution.clone());
            continue;
        }
        entries[at].placed = true;
        let entry = &entries[at];
        let waiting = |list: &[usize]| list.iter().rev().copied().filter(|other| !entries[*other].placed).collect::<Vec<_>>();
        let (after, before) = (waiting(&entry.after), waiting(&entry.before));
        pending.extend(after);
        pending.push(at);
        pending.extend(before);
    }
    run
}

fn apply_fallback(items: &mut Vec<Value>, entries: &mut [Entry], at: usize, diagnostics: &mut Vec<Value>) {
    let Some((_, _, state, fallback)) = entries[at].relative.clone() else { return };
    let state = if state == "present" { "absent" } else { &state };
    let contribution = &entries[at].contribution;
    let id = contribution.get("item_id").map_or_else(|| "undefined".into(), |v| v.as_str().map_or_else(|| json::stringify(v), str::to_owned));
    let (level, code, message) = match fallback.as_str() {
        "append_to_layer" => {
            let last = items.iter().rposition(|existing| existing.get("layer_id") == contribution.get("layer_id"));
            let place = last.map_or(items.len(), |last| last + 1);
            items.splice(place..place, with_attached(entries, at));
            ("warning", "relaymark.layer.anchor_fallback", format!("Layer item '{id}' used append_to_layer because its anchor is {state}."))
        }
        "omit" => ("warning", "relaymark.layer.anchor_omitted", format!("Layer item '{id}' was omitted because its anchor is {state}.")),
        _ => ("error", "relaymark.layer.anchor_unresolved", format!("Layer item '{id}' remains unresolved because its anchor is {state}.")),
    };
    entries[at].placed = true;
    diagnostics.push(diagnostic(level, code, message));
}

/// Registry-owned renderer requirements and the deterministic fallback for
/// every block a renderer cannot support.
pub fn negotiate_capabilities(document: &Value, supported: &[&str]) -> Vec<Value> {
    let supported: HashSet<&str> = supported.iter().copied().collect();
    let mut resolutions = Vec::new();
    fn visit(blocks: &[Value], visitor: &mut dyn FnMut(&Value)) {
        for block in blocks {
            visitor(block);
            let children: Vec<Value> = block.get("content").and_then(Value::as_array).into_iter().flatten().filter(|c| is_block_node(c)).cloned().collect();
            visit(&children, visitor);
        }
    }
    let blocks = document.get("blocks").and_then(Value::as_array).map(Vec::as_slice).unwrap_or(&[]);
    visit(blocks, &mut |block| {
        let Some(directive) = block.get("type").and_then(Value::as_str).and_then(directive_for_type) else { return };
        let Some(capability) = directive.capability() else { return };
        let fallback = directive.fallback().filter(|f| ["children", "plain_text", "summary", "omit"].contains(f)).unwrap_or("plain_text");
        let render = supported.contains(capability);
        resolutions
            .push(json!({"block_id": block.get("id"), "capability": capability, "supported": render, "disposition": if render { "render" } else { fallback }}));
    });
    resolutions
}
