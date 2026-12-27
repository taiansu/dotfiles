import { View, div } from "gpui-kit";
import { h_flex, v_flex } from "gpui-base";
import { closeOverlay, focused, home, notify, pickFolder, props, run, spaces, theme } from "herdr";

function quickActions() {
  if (spaces().find(s => s.active)?.machine) {
    notify({ title: "Quick Actions use local tools. Switch to a local space first.", level: "warning" });
    return;
  }
  run("terminal.open", {
    name: "Quick Actions", place: "tab",
    argv: ["/bin/zsh", `${home()}/.local/libexec/dotfiles/herdr-quick-actions.zsh`],
  });
}

function clearScreen() {
  const terminal = focused()?.terminal;
  if (!terminal) return;
  // The scrollback-push-clear ZLE widget is bound to ESC [ 1 ; 9 H, not Ctrl+L.
  for (const keys of ["escape", "[", "1", ";", "9", "shift-h"]) {
    run("terminal.send_key", { terminal, keys });
  }
}

const columns = [
  [
    ["n", "New space", "space.new"],
    ["$", "Rename space", "space.rename"],
    ["k", "Previous space", "space.prev"],
    ["j", "Next space", "space.next"],
    ["w", "Space picker", () => run("mod.open", { name: "picker" })],
    ["O", "Open project folder", pickFolder],
    ["y", "Quick Actions", quickActions],
    [";", "Settings", "app.settings"],
  ],
  [
    ["t", "New tab", "tab.new"],
    [",", "Rename tab", "tab.rename"],
    ["p", "Rename pane", "pane.rename"],
    ["|", "Split right", () => run("pane.split", { direction: "right" })],
    ["-", "Split down", () => run("pane.split", { direction: "down" })],
    ["z", "Zoom pane", "pane.zoom"],
    ["l", "Clear, keep scrollback", clearScreen],
    ["b", "Toggle sidebar", () => run("layout.toggle", { id: "sidebar" })],
  ],
];
const actions = new Map(columns.flat().map(([key, , action]) => [key, action]));

export default class Prefix extends View {
  init(_props, cx) {
    this.handle = cx.focus_handle();
    this.handle.focus();
  }

  choose(key, cx) {
    const overlay = props().overlay;
    const action = actions.get(key);
    if (action === pickFolder) {
      cx.spawn(async () => {
        try {
          const folder = await pickFolder({ prompt: "Open project in a new space" });
          if (folder) run("space.new", { folder, machine: "" });
        } catch (error) {
          notify({ title: "Cannot open project", body: String(error), level: "error" });
        } finally {
          closeOverlay(overlay);
        }
      });
      return;
    }
    closeOverlay(overlay);
    if (/^[1-9]$/.test(key)) run("tab.select", { index: Number(key) });
    else if (typeof action === "string") run(action);
    else if (action) action();
  }

  key(e, cx) {
    cx.stop_propagation();
    if (e.key === "up" || e.key === "down") {
      run(e.key === "up" ? "space.prev" : "space.next");
      return;
    }
    const { control, alt, platform, shift } = e.modifiers;
    if (control || alt || platform) return;
    const shifted = { "4": "$", "\\": "|", o: "O" };
    this.choose(shift && shifted[e.key] || e.key_char || e.key, cx);
  }

  render() {
    const t = theme();
    const button = ([key, label]) => h_flex().id(`prefix-${key}`).h(28).px(6).gap(9).items_center()
      .rounded(5).cursor_pointer().hover(s => s.bg(t.hover))
      .on_click((_event, cx) => this.choose(key, cx))
      .child(div().w(25).rounded(4).bg(t.raised).text_center().text_color(t.accent).font_semibold().child(key))
      .child(label);
    return v_flex().id("tui-prefix").track_focus(this.handle).on_key_down((e, cx) => this.key(e, cx))
      .size_full().p(14).gap(6).bg(t.popover).text_color(t.foreground).text_size(13)
      .child(h_flex().px(6).items_center().justify_between()
        .child(div().font_semibold().child("Ctrl+B"))
        .child(div().text_color(t.muted).text_size(12).child("↑ ↓  Navigate spaces     1–9  Select tab     Esc  Cancel")))
      .child(h_flex().gap(12).children(columns.map(rows => v_flex().flex_1().children(rows.map(button)))));
  }
}
