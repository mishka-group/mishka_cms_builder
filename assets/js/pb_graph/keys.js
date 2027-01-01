// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S GROUPING KEYS. `PbGraph` (`../pb_graph.js`) mixes these in and listens for
// them on the page. None of them is taken while a field has the focus, a window is open
// (`modalOpen`) or the right-press menu is up, and a held key does not repeat them.
//
//   * ⌘G (Ctrl+G) groups what is chosen, the parts chosen together or the part selected
//     (`graph_group` with `ids`); ⇧⌘G ungroups the selected group (`graph_ungroup` with `id`).
//     The part pressed last counts as selected at once, before the server marks it.
//   * Enter chooses the first of what the selected group holds, Shift+Enter the group the
//     selected part sits in (`graph_step` with `id` and `to`, `"in"` or `"out"`). Only with the
//     focus on the page, a card or a step: a focused port, line or button keeps its own Enter.
//   * F2 opens the name field over the selected step or group, as the Layers tree's F2 does over
//     a row; Enter or leaving it pushes `tree_rename`.

const TEXT_FIELD = /^(INPUT|TEXTAREA|SELECT)$/;

const typed = (el) => el && (el.isContentEditable || TEXT_FIELD.test(el.tagName));

// Whether a window that takes the whole editor is open. While one is, the keys of the canvas and of
// the page's shortcuts stay with it: the canvas behind it is out of reach. `data-pb-modal` marks one
// that closes itself on Escape, as Gervaz's question does (`closesItself`); `data-pb-over` one the
// page's own Escape closes (the page editor's sheet, the media preview).
export const CLOSES_ITSELF = "[data-pb-modal], [data-role=gervaz-question]";

export const closesItself = () => document.querySelector(CLOSES_ITSELF) !== null;

export const modalOpen = () =>
  closesItself() || document.querySelector("[data-pb-over]") !== null;

export const Keys = {
  // The part selected on the canvas: a step, or a group. The one pressed last counts at once,
  // before the server marks it (`caughtUp`), so a key pressed right after a click acts on it.
  selectedPart() {
    this.caughtUp?.();
    const pressed = this.pressed;
    const el =
      pressed &&
      (pressed.type === "node" ? this.node?.(pressed.id) : this.card?.(pressed.id));
    if (el) return { type: pressed.type, id: pressed.id, el };
    const node = this.el.querySelector("[data-graph-node][data-selected]");
    if (node) return { type: "node", id: node.dataset.graphNode, el: node };
    const card = this.el.querySelector("[data-card][data-selected]");
    if (card) return { type: "container", id: card.dataset.id, el: card };
    return null;
  },

  groupKey(event) {
    if (event.repeat || event.defaultPrevented || typed(event.target)) return;
    if (this.menu) return;
    if (event.target?.closest?.("[data-tree-row]")) return;

    if (event.code === "KeyG" || event.key?.toLowerCase() === "g") return this.groupPress(event);
    if (event.key === "Enter") return this.stepPress(event);
    if (event.key === "F2") return this.renamePress(event);
  },

  groupPress(event) {
    if (!(event.metaKey || event.ctrlKey) || event.altKey) return;
    if (this.el.dataset.editable !== "true") return void (this.selectedPart() && this.watching());

    if (event.shiftKey) {
      const part = this.selectedPart();
      if (part?.type !== "container") return;
      event.preventDefault();
      return this.pushEvent("graph_ungroup", { id: part.id });
    }

    const ids = this.chosenIds();
    if (ids.length === 0) return;
    event.preventDefault();
    this.pushEvent("graph_group", { ids });
  },

  stepPress(event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const target = event.target;
    const onCanvas =
      target === document.body ||
      target?.matches?.("[data-card], [data-grip], [data-graph-node]") === true;
    if (!onCanvas) return;
    const part = this.selectedPart();
    if (!part || (part.type === "node" && !event.shiftKey)) return;
    event.preventDefault();
    this.pushEvent("graph_step", { id: part.id, to: event.shiftKey ? "out" : "in" });
  },

  renamePress(event) {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return;
    if (document.querySelector("[data-tree-rename]")) return;
    const part = this.selectedPart();
    if (!part || this.watching()) return;
    event.preventDefault();
    const at = part.type === "container" ? part.el.querySelector("[data-grip]") || part.el : part.el;
    this.renameField(at.getBoundingClientRect(), {
      id: part.id,
      type: part.type,
      label: this.nameOf(part),
      back: () => null,
    });
  },
};
