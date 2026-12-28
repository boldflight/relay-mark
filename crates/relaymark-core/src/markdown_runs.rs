//! Readable Markdown for a line of inline nodes. As in prosemirror-markdown, a
//! mark stays open across the runs that share it, code is written innermost and
//! edge whitespace leaves emphasis. As in mdast-util-to-markdown, a letter that
//! would stop a delimiter from opening or closing is a character reference.

use regex::Regex;
use serde_json::Value;

use crate::error::{Result, bail};
use crate::json;

/// Marks Markdown has no syntax for, written as bare inline HTML pairs.
pub const HTML_MARKS: [(&str, &str, &str); 4] =
    [("<u>", "</u>", "underline"), ("<mark>", "</mark>", "highlight"), ("<sup>", "</sup>", "superscript"), ("<sub>", "</sub>", "subscript")];

/// The written order of marks that end together.
const ORDER: [&str; 8] = ["link", "strong", "emphasis", "strikethrough", "underline", "highlight", "superscript", "subscript"];

fn delimiter(kind: &str) -> Option<(&'static str, &'static str)> {
    Some(match kind {
        "strong" => ("**", "**"),
        "emphasis" => ("*", "*"),
        "strikethrough" => ("~~", "~~"),
        _ => return HTML_MARKS.iter().find(|(_, _, mark)| *mark == kind).map(|(open, close, _)| (*open, *close)),
    })
}

#[derive(Clone, PartialEq)]
struct Mark {
    rank: usize,
    open: String,
    close: String,
}

impl Mark {
    fn emphasis(&self) -> bool {
        matches!(ORDER[self.rank], "strong" | "emphasis" | "strikethrough")
    }
}

enum Leaf {
    Text(String),
    Code(String),
    /// A reference or a break. It carries no marks of its own.
    Atom(String),
}

struct Part {
    marks: Vec<Mark>,
    leaf: Leaf,
    /// Whitespace, a reference or a break: emphasis may cover it but never starts or ends at it.
    soft: bool,
    /// For a soft part, the marks that stay open until the next run.
    next: Vec<Mark>,
}

struct Piece {
    value: String,
    /// The delimiter character and whether it opens, for emphasis.
    delimiter: Option<(char, bool)>,
}

/// CommonMark's Unicode whitespace.
fn is_space(c: char) -> bool {
    matches!(c, '\t' | '\n' | '\u{b}' | '\u{c}' | '\r' | ' ' | '\u{a0}' | '\u{1680}' | '\u{2000}'..='\u{200a}' | '\u{202f}' | '\u{205f}' | '\u{3000}')
}

fn is_punctuation(c: char) -> bool {
    static PUNCTUATION: std::sync::OnceLock<Regex> = std::sync::OnceLock::new();
    PUNCTUATION.get_or_init(|| Regex::new(r"^[\p{P}\p{S}]$").expect("static pattern")).is_match(c.encode_utf8(&mut [0; 4]))
}

fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for (index, c) in text.char_indices() {
        // A literal tag that would read as a mark is escaped.
        let tag = || HTML_MARKS.iter().any(|(open, close, _)| text[index..].starts_with(open) || text[index..].starts_with(close));
        if matches!(c, '\\' | '`' | '*' | '_' | '[' | ']' | '{' | '}') || (c == '<' && tag()) {
            out.push('\\');
        }
        out.push(c);
    }
    out
}

fn code_span(text: &str) -> String {
    let longest = text.split(|c| c != '`').map(str::len).max().unwrap_or(0);
    let fence = "`".repeat(longest + 1);
    // CommonMark strips one space from each side, so an edge it would misread gains one.
    let stripped = text.len() > 1 && text.starts_with(' ') && text.ends_with(' ') && text.contains(|c| c != ' ');
    let pad = if text.starts_with('`') || text.ends_with('`') || stripped { " " } else { "" };
    format!("{fence}{pad}{text}{pad}{fence}")
}

/// The longest label written plain, in UTF-16 units. comrak reads a label over
/// 1000 bytes as text, which this many units and a space never reach.
const LONGEST_PLAIN_LABEL: usize = 333;

/// A reference with its label as it reads. Both readers take a reference as one
/// piece, so `*`, `_` or `<` in its label is no syntax. A label they would cut,
/// trim or decode keeps the stored source, which escapes it whole. So does one
/// comrak reads as text: with a `|`, or too long.
fn reference(node: &Value) -> String {
    let plain = |label: &str| {
        json::utf16_len(label) <= LONGEST_PLAIN_LABEL
            && label == json::js_trim(label)
            && !label.starts_with('"')
            && !label.contains(['\r', '\n', '[', ']', '\\', '`', '|'])
    };
    match (node["props"]["entityType"].as_str(), node["id"].as_str(), node["label"].as_str()) {
        (Some(kind), Some(id), Some(label)) if plain(label) => format!("[[{kind}: {id} | {label}]]"),
        _ => node["props"]["source"].as_str().unwrap_or("undefined").to_owned(),
    }
}

/// One inline node as its written marks and its leaf.
fn part(node: &Value) -> Result<Part> {
    let atom = |text: &str| Part { marks: Vec::new(), leaf: Leaf::Atom(text.to_owned()), soft: true, next: Vec::new() };
    match node["type"].as_str() {
        Some("hard_break") => return Ok(atom("  \n")),
        Some("relay.entity_ref") => return Ok(atom(&reference(node))),
        Some("relay.tag_ref") => return Ok(atom(node["props"]["source"].as_str().unwrap_or("undefined"))),
        _ => {}
    }
    let (mut marks, mut code, mut cursor) = (Vec::new(), false, node);
    loop {
        match cursor["type"].as_str().unwrap_or_default() {
            "text" => break,
            "code_span" => code = true,
            "small_caps" | "red_letter" | "ai_authored" => {}
            "link" => {
                let title = cursor.get("props").and_then(|p| p.get("title")).filter(|t| !t.is_null());
                let title = title.map(|t| format!(" {}", json::stringify(t))).unwrap_or_default();
                marks.push(Mark { rank: 0, open: "[".into(), close: format!("]({}{title})", cursor["href"].as_str().unwrap_or_default()) });
            }
            kind => {
                let (Some((open, close)), Some(rank)) = (delimiter(kind), ORDER.iter().position(|name| *name == kind)) else {
                    bail!("Unsupported inline projection")
                };
                marks.push(Mark { rank, open: open.into(), close: close.into() });
            }
        }
        cursor = &cursor["content"][0];
    }
    let text = cursor["text"].as_str().unwrap_or_default().to_owned();
    Ok(Part { marks, leaf: if code { Leaf::Code(text) } else { Leaf::Text(text) }, soft: false, next: Vec::new() })
}

/// Text joined where it is written alike, with edge whitespace as its own soft part.
fn parts(nodes: &[Value]) -> Result<Vec<Part>> {
    let mut joined: Vec<Part> = Vec::new();
    for node in nodes {
        let next = part(node)?;
        if let Some(last) = joined.last_mut()
            && last.marks == next.marks
            && let (Leaf::Text(text), Leaf::Text(more)) | (Leaf::Code(text), Leaf::Code(more)) = (&mut last.leaf, &next.leaf)
        {
            text.push_str(more);
            continue;
        }
        joined.push(next);
    }
    let mut out = Vec::new();
    for Part { marks, leaf, soft, .. } in joined {
        let Leaf::Text(text) = leaf else {
            out.push(Part { marks, leaf, soft, next: Vec::new() });
            continue;
        };
        let rest = text.trim_start_matches(is_space);
        let core = rest.trim_end_matches(is_space);
        let lead = &text[..text.len() - rest.len()];
        for (text, soft) in [(lead, true), (core, false), (&rest[core.len()..], true)] {
            if !text.is_empty() {
                out.push(Part { marks: marks.clone(), leaf: Leaf::Text(text.to_owned()), soft, next: Vec::new() });
            }
        }
    }
    Ok(out)
}

/// A mark covers a reference or a break, and emphasis covers whitespace, only between two runs that have it.
fn settle(parts: &mut [Part]) {
    let mut start = 0;
    while start < parts.len() {
        let end = start + parts[start..].iter().take_while(|part| part.soft).count();
        if end > start {
            let after = parts.get(end).map(|part| part.marks.clone()).unwrap_or_default();
            let mut kept = start.checked_sub(1).map(|before| parts[before].marks.clone()).unwrap_or_default();
            kept.retain(|mark| {
                ORDER[mark.rank] != "link"
                    && after.contains(mark)
                    && parts[start..end].iter().all(|part| matches!(part.leaf, Leaf::Atom(_)) || part.marks.contains(mark))
            });
            let mut open = after;
            for part in parts[start..end].iter_mut().rev() {
                part.marks.retain(|mark| !mark.emphasis() && !kept.contains(mark));
                part.marks.extend(kept.iter().cloned());
                part.next = open.clone();
                open.retain(|mark| part.marks.contains(mark));
            }
        }
        start = end + 1;
    }
}

/// Give every delimiter run neighbors that let CommonMark open and close it.
fn flank(mut pieces: Vec<Piece>) -> String {
    let plain = |c: Option<char>| c.filter(|c| !is_space(*c) && !is_punctuation(*c));
    let punctuation = |c: Option<char>| c.is_some_and(is_punctuation);
    let reference = |c: char| format!("&#x{:x};", c as u32);
    loop {
        let mut changed = false;
        let mut start = 0;
        while start < pieces.len() {
            let Some((mark, _)) = pieces[start].delimiter else {
                start += 1;
                continue;
            };
            let end = start + pieces[start..].iter().take_while(|piece| piece.delimiter.is_some_and(|(c, _)| c == mark)).count();
            let opens = |wanted: bool| pieces[start..end].iter().any(|piece| piece.delimiter.is_some_and(|(_, opens)| opens == wanted));
            let (opens, closes) = (opens(true), opens(false));
            // cmark-gfm looks past `~` for the neighbors of `*`, and markdown-it does not; satisfy both.
            for past in if mark == '*' { &[false, true][..] } else { &[false] } {
                let skipped = |piece: &&Piece| *past && piece.delimiter.is_some_and(|(c, _)| c == '~');
                let left = start.checked_sub(1 + pieces[..start].iter().rev().take_while(skipped).count());
                let right = end + pieces[end..].iter().take_while(skipped).count();
                let before = left.and_then(|left| pieces[left].value.chars().next_back());
                let after = pieces.get(right).and_then(|right| right.value.chars().next());
                if let (Some(left), Some(c)) = (left, plain(before).filter(|_| opens && punctuation(after))) {
                    let left = &mut pieces[left].value;
                    left.truncate(left.len() - c.len_utf8());
                    left.push_str(&reference(c));
                    changed = true;
                } else if let Some(c) = plain(after).filter(|_| closes && punctuation(before)) {
                    pieces[right].value.replace_range(..c.len_utf8(), &reference(c));
                    changed = true;
                }
            }
            start = end;
        }
        if !changed {
            return pieces.into_iter().map(|piece| piece.value).collect();
        }
    }
}

pub fn inline_markdown(nodes: &[Value]) -> Result<String> {
    let mut parts = parts(nodes)?;
    settle(&mut parts);
    let mut pieces: Vec<Piece> = Vec::new();
    let mut active: Vec<Mark> = Vec::new();
    let write = |mark: &Mark, opens: bool| Piece {
        value: if opens { mark.open.clone() } else { mark.close.clone() },
        delimiter: mark.open.chars().next().filter(|_| mark.emphasis()).map(|c| (c, opens)),
    };
    for (index, part) in parts.iter().enumerate() {
        // Emphasis around a mark that ends here ends before this whitespace, not after it.
        let (mut keep, mut ending) = (0, false);
        while let Some(mark) = active.get(keep).filter(|mark| part.marks.contains(mark) && !(ending && mark.emphasis())) {
            ending |= part.soft && !part.next.contains(mark);
            keep += 1;
        }
        pieces.extend(active.drain(keep..).rev().map(|mark| write(&mark, false)));
        let mut opening: Vec<&Mark> = part.marks.iter().filter(|mark| !active.contains(mark) && !(part.soft && mark.emphasis())).collect();
        let length = |mark: &Mark| parts[index..].iter().take_while(|part| part.marks.contains(mark)).count();
        opening.sort_by_key(|mark| (std::cmp::Reverse(length(mark)), mark.rank));
        for mark in opening {
            pieces.push(write(mark, true));
            active.push(mark.clone());
        }
        let value = match &part.leaf {
            Leaf::Text(text) => escape(text),
            Leaf::Code(text) => code_span(text),
            Leaf::Atom(source) => source.clone(),
        };
        pieces.push(Piece { value, delimiter: None });
    }
    pieces.extend(active.iter().rev().map(|mark| write(mark, false)));
    Ok(flank(pieces))
}
