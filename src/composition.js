import { isBlockNode } from "./node-kind.js";

const roles = new Set(["authored", "source", "generated", "discussion", "ink"]);
const placements = new Set(["before", "after", "slot"]);
const fallbacks = new Set(["append_to_layer", "omit", "unresolved"]);
const anchorStates = new Set(["present", "absent", "stale", "undisclosed"]);

/**
 * Deterministically composes already-authorized layer contributions into a linear list.
 * It never performs authorization and never copies the result back into authored source.
 *
 * Contributions are ordered once, by layer then item. Contributions attached to
 * one block keep that order on either side of it, so A then B placed after a
 * paragraph read paragraph, A, B, whichever layer brought the paragraph.
 */
export function composeLayerContributions(layers) {
  const diagnostics = [];
  const ordered = [];

  for (const layer of [...(layers || [])].sort(compareRankAndID)) {
    if (!roles.has(layer.role)) {
      diagnostics.push(error("relaymark.layer.role", `Layer '${layer.id || "unknown"}' has an unsupported semantic role.`));
      continue;
    }

    for (const item of [...(layer.items || [])].sort(compareRankAndID)) {
      if (!isBlockNode(item.block)) {
        diagnostics.push(error("relaymark.layer.block", `Layer item '${item.id || "unknown"}' must contain one RelayMark block.`));
        continue;
      }

      const entry = {
        contribution: { layer_id: layer.id, layer_role: layer.role, item_id: item.id, block: item.block },
        before: [],
        after: [],
        placed: false
      };

      if (item.placement && item.placement.kind !== "slot") {
        const { kind, anchor, anchor_state: state = "present", fallback = "unresolved" } = item.placement;
        if (!placements.has(kind) || !anchorStates.has(state) || !fallbacks.has(fallback)) {
          diagnostics.push(error("relaymark.layer.placement", `Layer item '${item.id || "unknown"}' has invalid placement metadata.`));
          continue;
        }
        entry.relative = { kind, blockID: anchor?.block_id, state, fallback };
      }
      ordered.push(entry);
    }
  }

  const byBlock = new Map();
  for (const entry of ordered) {
    if (!byBlock.has(entry.contribution.block.id)) byBlock.set(entry.contribution.block.id, entry);
  }
  const items = [];
  for (const entry of ordered) {
    const target = entry.relative?.state === "present" ? byBlock.get(entry.relative.blockID) : undefined;
    if (target && target !== entry) target[entry.relative.kind].push(entry);
  }
  for (const entry of ordered) if (!entry.relative) items.push(...withAttached(entry));
  // What is left has no target here, or is attached to something that has none.
  const attachedToWaiting = new Set(ordered.flatMap(({ before, after }) => [...before, ...after]));
  for (const waiting of [ordered.filter((entry) => !attachedToWaiting.has(entry)), ordered]) {
    for (const entry of waiting) if (!entry.placed) applyFallback(items, entry, diagnostics);
  }

  return {
    type: "relaymark.composed_paper",
    items,
    diagnostics
  };
}

/** A contribution between everything attached to it, as one run. */
function withAttached(root) {
  const run = [];
  const pending = [root];
  while (pending.length) {
    const entry = pending.pop();
    if (entry.placed) {
      run.push(entry.contribution);
      continue;
    }
    entry.placed = true;
    pending.push(...entry.after.filter(({ placed }) => !placed).reverse(), entry, ...entry.before.filter(({ placed }) => !placed).reverse());
  }
  return run;
}

function applyFallback(items, entry, diagnostics) {
  const { contribution, relative } = entry;
  const { fallback } = relative;
  const id = contribution.item_id;
  const state = relative.state === "present" ? "absent" : relative.state;

  if (fallback === "append_to_layer") {
    const last = items.findLastIndex(({ layer_id: layerID }) => layerID === contribution.layer_id);
    items.splice(last < 0 ? items.length : last + 1, 0, ...withAttached(entry));
    diagnostics.push(warning("relaymark.layer.anchor_fallback", `Layer item '${id}' used append_to_layer because its anchor is ${state}.`));
    return;
  }

  entry.placed = true;
  if (fallback === "omit") {
    diagnostics.push(warning("relaymark.layer.anchor_omitted", `Layer item '${id}' was omitted because its anchor is ${state}.`));
    return;
  }

  diagnostics.push(error("relaymark.layer.anchor_unresolved", `Layer item '${id}' remains unresolved because its anchor is ${state}.`));
}

function compareRankAndID(left, right) {
  const rank = (left.rank || 0) - (right.rank || 0);
  return rank || String(left.id || "").localeCompare(String(right.id || ""));
}

function warning(code, message) {
  return { level: "warning", code, message };
}

function error(code, message) {
  return { level: "error", code, message };
}
