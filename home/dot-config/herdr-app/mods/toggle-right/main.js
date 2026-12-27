import { View, div } from "gpui-kit";
import { checking, closeOverlay, exec, focused, notify, panes, props, run, spaces, theme } from "herdr";

// Stow links each file separately. Herdr permits a linked entry point but
// rejects relative imports that resolve outside the installed mod directory.
// The core's tab tree supplies the split geometry missing from panes().
function collect(node, left, right, top, bottom, leaves) {
  if (node.type === "block") {
    leaves.push({ id: node.id, left, right, top, bottom });
    return;
  }
  if (node.type !== "row" && node.type !== "column") throw new Error("Unknown split layout");
  const row = node.type === "row";
  const total = node.children.reduce((sum, child) => sum + (child.size?.weight ?? 1), 0);
  let start = row ? left : top;
  let used = 0;
  for (const child of node.children) {
    const weight = child.size?.weight ?? 1;
    if (child.size?.px != null || !(weight > 0)) throw new Error("Unsupported pane size");
    used += weight;
    const end = row ? left + (right - left) * used / total : top + (bottom - top) * used / total;
    if (row) collect(child, start, end, top, bottom, leaves);
    else collect(child, left, right, start, end, leaves);
    start = end;
  }
}

// Close the right neighbor with the most shared edge, or the current pane
// when it is rightmost. A vertical split alone is not a right-hand pane.
function closeTarget(root, id) {
  const leaves = [];
  collect(root, 0, 1, 0, 1, leaves);
  const current = leaves.find(p => p.id === id);
  if (!current) throw new Error("The selected pane is no longer in this tab");
  let best = null;
  let overlap = 0;
  for (const pane of leaves) {
    if (Math.abs(pane.left - current.right) > 1e-9) continue;
    const shared = Math.min(pane.bottom, current.bottom) - Math.max(pane.top, current.top);
    if (shared > overlap) {
      best = pane.id;
      overlap = shared;
    }
  }
  return best ?? (current.left > 0 ? id : null);
}

async function toggle() {
  const source = focused();
  if (!source?.pane || !source.terminal || source.shown) return;
  const here = panes().filter(p => p.tab === source.tab);
  if (!here.some(p => p.pane === source.pane && p.terminal === source.terminal)) return;
  const split = () => run("pane.split", { pane: source.pane, direction: "right" });
  if (here.length === 1) return split();

  const space = spaces().find(s => s.id === source.space);
  if (!space) return;
  const prefix = space.machine ? `${space.machine}/` : "";
  const request = { jsonrpc: "2.0", id: 1, method: "doc.get", params: { name: "herdr-app", on: space.machine } };
  const result = await exec("/bin/sh", ["-c", 'printf "%s\\n" "$1" | hc connect', "sh", JSON.stringify(request)], { timeout: 3000 });
  if (result.code !== 0) throw new Error(result.stderr);
  const reply = JSON.parse(result.stdout);
  if (reply.error) throw new Error(reply.error.message);
  const tab = reply.result.value.spaces.find(s => prefix + s.id === source.space)
    ?.tabs.find(t => prefix + t.id === source.tab);
  if (!tab) throw new Error("The selected tab is no longer available");

  // Focus or structure may have changed while the core was replying.
  const now = focused();
  if (now?.pane !== source.pane || now.terminal !== source.terminal || now.tab !== source.tab) return;
  const target = closeTarget(tab.root, source.pane.slice(prefix.length));
  if (!target) return split();
  const pane = prefix + target;
  const before = here.find(p => p.pane === pane);
  if (!before?.terminal || !panes().some(p => p.tab === source.tab && p.pane === pane && p.terminal === before.terminal)) {
    throw new Error("The neighboring pane changed or is not a terminal");
  }
  run("pane.close", { pane });
}

export default class ToggleRight extends View {
  init(_props, cx) {
    const overlay = props()?.overlay;
    if (checking() || !overlay) return;
    cx.spawn(async () => {
      try {
        await toggle();
      } catch (error) {
        notify({ title: "Cannot toggle right pane", body: String(error), level: "error" });
      } finally {
        closeOverlay(overlay);
      }
    });
  }

  render() {
    return div().px(12).py(8).text_size(13).text_color(theme().muted).child("Toggling right pane…");
  }
}
