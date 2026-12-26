//! `relaymark-core`: the one RelayMark engine.
//!
//! Every conversion the reference runtime (JavaScript) and the Elixir adapter
//! each implement today, in one crate that runs natively on the server, on
//! Apple platforms and, through WebAssembly, in browsers:
//!
//! | Job | Functions |
//! |---|---|
//! | Markdown to document | [`parse_document`] |
//! | Document to stored source | [`serialize_document`] (the exact `relaymark-ast` interchange) |
//! | Document to Markdown | [`project_markdown`] |
//! | Document to HTML | [`render_html`] |
//! | Validation | [`normalize_document`], [`validate`], [`project_manifest`], [`compile`] |
//! | Snapshot / editor import | [`document_to_snapshot`], [`snapshot_to_document`], [`document_to_prosemirror`], [`prosemirror_to_document`], [`import`] |
//! | HTML import | [`import::html`], [`import::clipboard_html`] |
//!
//! Values are JSON ([`serde_json::Value`]) with object key order preserved, so
//! [`to_json`] reproduces the reference runtime's bytes. The specification in
//! `spec/relaymark/` (editor schema, directive registry, JSON Schemas) is
//! compiled in; there is no other copy of it here.

#![forbid(unsafe_code)]
#![warn(missing_docs)]

mod anchors;
mod adapter;
mod clipboard_navigation;
mod collection_set;
mod compile;
mod compose;
mod content_edit;
mod controls;
mod error;
mod html;
mod html_import;
mod inline;
mod input_rules;
pub mod jobs;
mod json;
mod json_schema;
mod jsre;
mod links;
mod manifest;
mod markdown_runs;
mod mdurl;
mod migrate;
mod node_kind;
#[allow(dead_code)]
mod pm;
mod reading;
mod registry;
mod schema;
mod snapshot;
mod source;
mod settings_rebase;
mod task_drafts;
mod transport;
mod validate;

pub use error::{Error, Result};
pub use serde_json::Value;

/// Source text to the canonical document AST. An exact `relaymark-ast` fence
/// is decoded as-is; anything else is CommonMark plus RelayMark directives,
/// with block identities derived from `namespace` (the source text when `None`)
/// and each block's position, so re-importing the same source is stable.
pub fn parse_document(source: &str, namespace: Option<&str>) -> Result<Value> {
    source::parse_document(source, namespace)
}

/// The stored source form: one `relaymark-ast` fence holding the normalized
/// document JSON. Refuses documents that are not canonical-admissible.
pub fn serialize_document(document: &Value) -> Result<String> {
    source::serialize_document(document)
}

/// Readable Markdown for search, export and review. Derived, never stored.
pub fn project_markdown(document: &Value) -> Result<String> {
    source::project_markdown(document)
}

/// Safe static HTML. Links are hardened; hosts hydrate widgets.
pub fn render_html(document: &Value) -> Result<String> {
    html::render_document(document)
}

/// Canonical semantic normalization (adjacent equal text runs join); refuses
/// any document the editor schema or the AST contract would not admit.
pub fn normalize_document(document: &Value) -> Result<Value> {
    snapshot::normalize_document(document)
}

/// Document to the portable XML snapshot of the collaborative fragment.
pub fn document_to_snapshot(document: &Value) -> Result<Value> {
    snapshot::document_to_snapshot(document)
}

/// Portable XML snapshot (for example from Yjs/Yrs) to the document.
pub fn snapshot_to_document(snapshot: &Value) -> Result<Value> {
    snapshot::snapshot_to_document(snapshot)
}

/// Document to editor (ProseMirror/TipTap) JSON in the canonical schema.
pub fn document_to_prosemirror(document: &Value) -> Result<Value> {
    adapter::to_prosemirror(document)
}

/// Editor (ProseMirror/TipTap) JSON to the document. Strict and lossless.
pub fn prosemirror_to_document(prosemirror: &Value) -> Result<Value> {
    adapter::to_relaymark(prosemirror)
}

/// Authored destinations (explicit anchors, then headings) of a document.
pub fn paper_destinations(document: &Value) -> Result<Vec<Value>> {
    let normalized = normalize_document(document)?;
    Ok(controls::paper_destinations(&adapter::to_prosemirror(&normalized)?))
}

/// Canonical `[[Type: id | label]]` source of an inline entity reference.
pub fn entity_reference_source(entity_type: &str, entity_id: &str, label: &str) -> Result<String> {
    inline::build_entity_reference_source(Some(&Value::from(entity_type)), Some(&Value::from(entity_id)), Some(&Value::from(label)))
}

/// Canonical one-line source of an authored Paper control from its
/// `{"control": ..., <fields>}` properties.
pub fn paper_control_source(props: &Value) -> Result<String> {
    let Some(map) = props.as_object() else { return Err(Error::new("Invalid paper control")) };
    let control = map.get("control").and_then(Value::as_str).unwrap_or_default();
    let authored = map.iter().filter(|(k, _)| *k != "control").map(|(k, v)| (k.clone(), v.clone())).collect();
    controls::canonical_control_source(control, &authored)
}

/// The parts of a strict `@EntityRef(...)` block reference source:
/// `{id, entityId, label, projection, body, source}`, or `None`.
pub fn parse_entity_reference(source: &str) -> Option<Value> {
    let parsed = controls::parse_entity_reference_source(source)?;
    Some(serde_json::json!({"id": parsed.id, "entityId": parsed.entity_id, "label": parsed.label,
        "projection": parsed.projection, "body": parsed.body, "source": parsed.source}))
}

/// Validate editor typing attributes (marks and link properties).
pub fn validate_text_attributes(attributes: &Value) -> Result<()> {
    inline::validate_text_attributes(attributes)
}

/// Semantic diagnostics for a conformance AST. `context` carries host-only
/// facts (`{"surface": "scripture_ask"}`) and may be `Value::Null`.
pub fn validate(document: &Value, context: &Value) -> Vec<Value> {
    validate::validate_document(document, context)
}

/// Diagnostics for a single directive block, without evidence resolution.
pub fn validate_directive(block: &Value) -> Vec<Value> {
    validate::validate_directive_node(block)
}

/// The manifest projection of a document with the given diagnostics.
pub fn project_manifest(document: &Value, diagnostics: &[Value]) -> Value {
    manifest::project_manifest(document, diagnostics)
}

/// Plain text of any AST node or node list; references contribute labels.
pub fn plain_text(node: &Value) -> String {
    manifest::to_plain_text(node)
}

/// Compile plain RelayMark composition source to `{document, manifest, diagnostics}`.
pub fn compile(source: &str) -> Value {
    compile::compile(source)
}

/// Serialize the human-authored subset of a conformance AST to deterministic
/// RelayMark composition source.
pub fn serialize_source(document: &Value) -> Result<String> {
    compile::serialize(document)
}

/// Deterministic linear composition of already-authorized layer contributions.
pub fn compose_layers(layers: &Value) -> Value {
    compose::compose_layers(layers)
}

/// Capability resolutions for a renderer supporting `supported` capability ids.
pub fn negotiate_capabilities(document: &Value, supported: &[&str]) -> Vec<Value> {
    compose::negotiate_capabilities(document, supported)
}

/// Validate an exact transported Agent Answer document and manifest pair.
pub fn validate_transported_agent_answer_pair(document_json: &[u8], manifest_json: &[u8], context: &Value) -> Result<Value> {
    transport::validate_transported_agent_answer_pair(document_json, manifest_json, context)
}

/// JSON Schema errors of `value` against a packaged schema file name such as
/// `relaymark-document.schema.json`.
pub fn validate_schema(value: &Value, schema_file: &str) -> Vec<Value> {
    json_schema::validate(value, schema_file)
}

/// `JSON.stringify` of a value: the reference runtime's exact bytes.
pub fn to_json(value: &Value) -> String {
    json::stringify(value)
}

/// The canonical compatibility contract with its physical schema hash.
pub fn contract() -> Value {
    let mut contract: Value = serde_json::from_str(schema::CONTRACT_JSON).unwrap_or(Value::Null);
    let encoding: Value = serde_json::from_str(schema::ATTRIBUTE_ENCODING_JSON).unwrap_or(Value::Null);
    let hash = json::canonical_sha256(&serde_json::json!({"editor_schema": schema::editor_schema().source, "xml_attribute_encoding": encoding}));
    contract["schema_hash"] = Value::String(hash);
    contract
}

/// Admits a stored or received document descriptor only when it is exactly this
/// engine's [`contract`]: contract version, schema, source contract and physical
/// schema hash. Anything else (a document written before the hash, or by an
/// engine with another physical encoding) is refused with one message, so a
/// client recovers through its existing path instead of reading it.
pub fn admit_descriptor(descriptor: &Value) -> Result<Value> {
    if descriptor == &contract() {
        Ok(descriptor.clone())
    } else {
        Err(Error::new("Unsupported document descriptor"))
    }
}

/// The canonical editor schema (`spec/relaymark/editor-schema.json`).
pub fn editor_schema() -> &'static Value {
    &schema::editor_schema().source
}

/// Logical editor attributes to the physical XML attributes collaborative
/// replicas store (form settings one field per attribute; nulls omitted).
pub fn encode_attributes(node: &str, attributes: &Value) -> Result<Value> {
    let Some(map) = attributes.as_object() else { return Err(Error::new("Invalid settings attributes")) };
    snapshot::encode_attributes(node, map).map(Value::Object)
}

/// Physical XML attributes back to logical editor attributes.
pub fn decode_attributes(node: &str, attributes: &Value) -> Result<Value> {
    snapshot::decode_attributes(node, attributes).map(Value::Object)
}

/// Whether an image source may be kept in a paper: HTTPS or durable host media.
pub fn safe_image_source(source: &str) -> bool {
    links::safe_image_source(source)
}

/// The generic directive editor nodes: `{type, name, content, attributes,
/// allowed_children, pm_allowed_children, minimum_children}` each.
pub fn directive_definitions() -> Value {
    let schema = editor_schema();
    let definitions = registry::registry()
        .nodes
        .iter()
        .map(|node| {
            let content =
                schema["nodes"].as_array().into_iter().flatten().find(|spec| spec["name"] == node.name).map_or(Value::Null, |spec| spec["content"].clone());
            let pm: Vec<&str> = node.allowed_children.iter().flat_map(|child| registry::pm_names_for(child).unwrap_or_default().iter().copied()).collect();
            serde_json::json!({
                "type": node.ast_type,
                "name": node.name,
                "content": content,
                "attributes": node.attributes,
                "allowed_children": node.allowed_children,
                "pm_allowed_children": pm,
                "minimum_children": node.minimum_children,
            })
        })
        .collect();
    Value::Array(definitions)
}

/// Native editing: canonical step application and the causal write plan,
/// over admitted editor JSON (content-edit.js).
pub mod edit {
    use super::{Result, Value};

    /// `applyContentEdit(document, operation, {maximumSteps})`: `{document,
    /// authored_document, step_maps, retained_ranges, inserted_ranges,
    /// copied_subtree_ranges}`.
    pub fn apply(document: &Value, operation: &Value, maximum_steps: Option<&Value>) -> Result<Value> {
        let maximum = match maximum_steps {
            None => 512,
            Some(value) => match value.as_u64().filter(|n| (1..=4096).contains(n)) {
                Some(n) => n as usize,
                None => return Err(crate::Error::new("Invalid or oversized canonical content edit")),
            },
        };
        crate::content_edit::apply_content_edit(document, operation, maximum).map(|applied| applied.to_json())
    }

    /// `planContentEditTextWrite(prepared, sourceParent, sourceGroup,
    /// targetParent, targetGroup, sourceSpan?)`: a Yjs text delta.
    pub fn plan_text_write(
        prepared: &Value,
        source_parent: &Value,
        source_group: &Value,
        target_parent: &Value,
        target_group: &Value,
        span: Option<&Value>,
    ) -> Result<Value> {
        crate::content_edit::plan_text_write(prepared, source_parent, source_group, target_parent, target_group, span)
    }

    /// `createContentEditCommand(document, {command, selection})`: `{kind,
    /// retained_ids, steps, document, selection, stored_marks,
    /// stored_text_attributes}`.
    pub fn command(document: &Value, request: &Value) -> Result<Value> {
        crate::content_edit::create_content_edit_command(document, request)
    }

    /// `{selection, text}` typed into `document`: the typed Markdown shortcut it
    /// completes, as the editing command evidence plus `rule`, or null.
    pub fn input_rule(document: &Value, request: &Value) -> Result<Value> {
        crate::input_rules::apply(document, request)
    }

    /// The characters a typed shortcut can end with.
    pub fn input_rule_triggers() -> &'static str {
        crate::input_rules::triggers()
    }

    /// Whether typing `typed` after a textblock's `before` text could complete a shortcut.
    pub fn input_rule_matches(before: &str, typed: &str) -> bool {
        crate::input_rules::matches(before, typed)
    }

    /// `planClipboardAnchorAllocation(input)`: anchor renames for a paste.
    pub fn plan_clipboard_anchors(input: &Value) -> Result<Value> {
        crate::clipboard_navigation::plan_anchor_allocation(input)
    }

    /// `planClipboardHeadingNavigation(input)`: heading, link and button
    /// repairs for a paste, with their correspondence.
    pub fn plan_clipboard_headings(input: &Value) -> Result<Value> {
        crate::clipboard_navigation::plan_heading_navigation(input)
    }

    /// The unlinked task items a document holds as draft Tasks:
    /// `[{block_id, operation_id, title, text, done, intent, parent_entity_id, path}]`.
    pub fn task_drafts(document: &Value, options: &Value) -> Result<Value> {
        crate::task_drafts::drafts(document, options)
    }

    /// `{armed}` after an editing event, from `[before, after]`.
    pub fn task_draft_arm(documents: &Value, options: &Value) -> Result<Value> {
        crate::task_drafts::arm(documents, options)
    }

    /// The armed drafts an editing boundary finishes, as block ids.
    pub fn task_draft_boundary(document: &Value, options: &Value) -> Result<Value> {
        crate::task_drafts::boundary(document, options)
    }

    /// `{settings}` to write after a concurrent change to one question's aggregate
    /// `settings`, from `[base, local, incoming]`; `null` when nothing is left to write.
    pub fn settings_rebase(input: &Value) -> Result<Value> {
        crate::settings_rebase::rebase(input)
    }

    /// The smart-list evaluator (spec/relaymark/collection-set-v1.json): the
    /// page of held cards a Composer set shows, `{status, ids, total, page, page_count}`.
    pub fn collection_set(input: &Value) -> Result<Value> {
        crate::collection_set::evaluate(input)
    }

    /// `prepareContentEditWrite(before, steps, after)`.
    pub fn prepare_write(before: &Value, steps: &Value, after: &Value) -> Result<Value> {
        crate::content_edit::prepare_content_edit_write(before, steps, after)
    }
}

/// The passages and notes of long-form and reference text, in reading order
/// (`spec/relaymark/reading/README.md`).
pub fn reading_outline(document: &Value) -> Result<Value> {
    reading::outline(document)
}

/// Anchors for ink and comments, and where their marks read and draw
/// (`spec/relaymark/annotations/README.md`).
pub mod anchor {
    use crate::{Result, Value};

    /// `[{id, text}]`: every identified block of a canonical document in reading order.
    pub fn blocks(document: &Value) -> Result<Value> {
        crate::anchors::blocks(document)
    }

    /// `{source, blocks, start, end, range?}` to a text anchor.
    pub fn capture(input: &Value) -> Result<Value> {
        crate::anchors::capture(input)
    }

    /// `{anchor, source, blocks, positions?}` to where the anchor is now.
    pub fn resolve(input: &Value) -> Result<Value> {
        crate::anchors::resolve(input)
    }

    /// `{blocks, annotations}` to the one reading order.
    pub fn order(input: &Value) -> Result<Value> {
        crate::anchors::order(input)
    }

    /// `{state, captured, current}` to `{placement, scale}`.
    pub fn place_drawing(input: &Value) -> Result<Value> {
        crate::anchors::place_drawing(input)
    }
}

/// Finite historical conversions, each run once at a recorded boundary with a
/// retained namespace. Ordinary editing never calls these.
pub mod import {
    use super::{Result, Value};

    /// Prerelease AST to the canonical document: `{document, identity_mapping}`.
    pub fn document(original: &Value, namespace: &str) -> Result<Value> {
        crate::migrate::import_document(original, namespace)
    }

    /// Historical source (exact or Markdown): `{document, identity_mapping}`.
    pub fn source(source: &str, namespace: &str) -> Result<Value> {
        crate::migrate::import_document_source(source, namespace)
    }

    /// Historical XML snapshot: `{snapshot, document, identity_mapping,
    /// normalizations, requires_reconstruction}`; the normalizations are edits
    /// for the host's existing CRDT transaction.
    pub fn snapshot(original: &Value, namespace: &str) -> Result<Value> {
        crate::migrate::import_document_snapshot(original, namespace)
    }

    /// Retained rendered HTML (`None`: retained as absent): the snapshot
    /// import's result plus the normalizations the HTML import made. Only HTML
    /// whose every element, attribute, mark and character the canonical rules
    /// account for is admitted.
    pub fn html(html: Option<&str>, namespace: &str) -> Result<Value> {
        crate::html_import::import_document(html, namespace)
    }

    /// Clipboard HTML to an editor slice: `{slice: {content, openStart,
    /// openEnd}, normalizations}`. Relay's own clipboard HTML is read exactly;
    /// HTML from other applications is read as the web editor reads a paste.
    pub fn clipboard_html(html: &str, namespace: &str) -> Result<Value> {
        crate::html_import::import_clipboard(html, namespace)
    }

    /// Saved form publication: `{document, identity_mapping, normalizations}`.
    pub fn form_publication(publication: &Value, namespace: &str, retained_source: Option<&str>) -> Result<Value> {
        crate::migrate::import_form_publication(publication, namespace, retained_source)
    }
}
