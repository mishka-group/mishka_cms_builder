// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// The Layers tree's hands (`MishkaCmsBuilderWeb.Live.KindTree`, rows marked `data-tree-row`).
// `PbGraph` (`../pb_graph.js`) mixes these in and listens for them on the page, since the tree
// sits in the left panel, outside the canvas.
//
//   * A press on a row chooses its part (the row's own `phx-click`) and brings its card into view.
//     Shift-click (or ⌘-click, Ctrl-click) on a step's or a group's row adds it to the parts chosen
//     together on the canvas, or takes it away, as on the canvas itself; its row is marked.
//   * A row carried by the pointer shows a line where it would go: before or after another row of
//     its kind, or, held over the middle of a group's row, inside that group (the row is lit). The
//     release pushes `tree_drop` once (`type`, `id`, `parent`, `index`: the place among what the
//     group holds, its steps and the groups inside it, counted without the carried one). Escape, or a release anywhere else, does
//     nothing. A row the canvas's edges show ("→ target") is not carried; nor is a row the kind
//     keeps where it is (`data-tree-fixed`), and the canvas's note says why (`tree_fixed`).
//   * A double press, or F2, opens a field over the row's name: Enter or leaving the field pushes
//     `tree_rename`, Escape keeps the name. The field sits on the page, not in the row, so the
//     patch a press's own selection brings does not take it, or what was typed, away.
//   * A part chosen anywhere has its row scrolled into the middle of the list when it is out of view
//     (`pb:graph-tree-reveal`, after the server unfolded its groups); a row pressed scrolls the
//     canvas to its card.
//   * The row with the focus, or a press inside it, answers Up and Down (choose the next row), Left
//     and Right (fold, unfold), Enter (choose, the Inspector opens), Escape (choose nothing, and the
//     row lets go of the focus, so no ring stays on it) and Delete (`ctx` `remove`). ⌘F puts the
//     cursor in the filter box.
//   * Alt+Up and Alt+Down on a step's row send the `tree_drop` a drag past the row above or below
//     sends (`treeStep`): at the end of its group the step goes to the group before or after. The
//     focus stays on the step.
//   * A row under the mouse, or one the keyboard's focus is on, previews its part on the canvas
//     (`data-hover-preview`, drawn as a dashed outline): a step's card; a group's with everything
//     inside it, folded in the list or not; a pipe with the parts at its two ends. It is a preview
//     only, drawn in the browser alone: nothing is chosen, scrolled or asked of the server. It
//     goes as the pointer or the focus leaves, and while anything is carried; a finger previews
//     nothing. After a patch it is drawn again, or gone with its row.
//   * `pb:graph-rename` on the page (a kind's Rename button) opens the same name field over the
//     Inspector's name, at once (`renameFrom`).

import { dropIndex } from "./geometry.js";

const TRAVEL = 4;

const rowOf = (el) => el?.closest?.("[data-tree-row]");
const treeRowOf = (el) => el?.closest?.("[data-graph-tree] [data-tree-row]") || null;
const typed = (el) => el && (el.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName));

export const Tree = {
  treeDown(event) {
    const row = rowOf(event.target);
    if (!row || event.button !== 0 || typed(event.target)) return;
    if (event.target.closest("[data-tree-toggle]")) return;
    const tree = row.closest("[data-graph-tree]");
    if (!tree || tree.dataset.editable !== "true" || row.dataset.treeType === "edge") return;
    this.endTree();
    this.treeDrag = {
      row,
      tree,
      id: row.dataset.treeRow,
      type: row.dataset.treeType,
      fixed: row.dataset.treeFixed === "true",
      start: [event.clientX, event.clientY],
      moved: false,
      drop: null,
      line: null,
    };
    window.addEventListener("pointermove", this.onTreeMove);
    window.addEventListener("pointerup", this.onTreeUp);
    window.addEventListener("pointercancel", this.onTreeCancel);
    window.addEventListener("keydown", this.onTreeKeyCancel, true);
  },

  treeMove(event) {
    const drag = this.treeDrag;
    if (!drag) return;
    if (!drag.moved) {
      if (Math.hypot(event.clientX - drag.start[0], event.clientY - drag.start[1]) < TRAVEL) return;
      if (drag.fixed) return this.treeFixed(drag);
      drag.moved = true;
      drag.row.dataset.treeLifted = "true";
      this.hoverPaint();
    }
    event.preventDefault();
    this.treeTo(drag, event.clientX, event.clientY);
  },

  // A press let go on the row it started on is that row's own click. A patch between the two (the
  // Find box's last change, flushed as it lost the focus) can redraw the rows under the pointer,
  // and then no click comes: the press still chooses the row it started on.
  treePressed(drag, event) {
    const under = rowOf(document.elementFromPoint?.(event.clientX, event.clientY));
    if (under?.dataset.treeRow === drag.id && under.isConnected && drag.row.isConnected) return;
    this.pushEvent("tree_select", { type: drag.type, id: drag.id });
  },

  // A row the kind keeps where it is is not carried: the canvas says why, in the kind's own
  // words when the server has them (`tree_fixed`), the builder's otherwise.
  treeFixed(drag) {
    this.endTree();
    const fallback = this.el.dataset.noteTreeFixed;
    Promise.resolve(this.pushEvent("tree_fixed", { id: drag.id }))
      .then((reply) => this.note(reply?.note || fallback))
      .catch(() => this.note(fallback));
  },

  treeTo(drag, x, y) {
    const over = rowOf(document.elementFromPoint?.(x, y));
    const rows = Array.from(drag.tree.querySelectorAll("[data-tree-row]"));
    this.clearTreeMarks(drag);
    drag.drop = null;
    if (!over || over === drag.row || !drag.tree.contains(over)) return;

    const rect = over.getBoundingClientRect();
    const share = rect.height > 0 ? (y - rect.top) / rect.height : 0.5;
    const overType = over.dataset.treeType;

    if (overType === "container" && share > 0.25 && share < 0.75) {
      over.dataset.treeInto = "true";
      drag.drop = { parent: over.dataset.treeRow, index: drag.type === "node" ? 0 : null };
      return;
    }

    if (drag.type === "node" && overType === "node") {
      const parent = over.dataset.treeParent;
      const siblings = rows.filter(
        (row) =>
          (row.dataset.treeType === "node" || row.dataset.treeType === "container") &&
          row.dataset.treeParent === parent &&
          row !== drag.row,
      );
      const middles = siblings.map((row) => {
        const box = row.getBoundingClientRect();
        return box.top + box.height / 2;
      });
      drag.drop = { parent, index: dropIndex(middles, y) };
      this.treeLine(drag, over, share < 0.5);
      return;
    }

    if (drag.type === "node" && overType === "container") {
      drag.drop = { parent: over.dataset.treeRow, index: 0 };
      over.dataset.treeInto = "true";
      return;
    }

    if (drag.type === "container" && overType !== "edge") {
      const parent = overType === "container" ? over.dataset.treeParent || "" : over.dataset.treeParent;
      drag.drop = { parent: parent || "", index: null };
      this.treeLine(drag, over, share < 0.5);
    }
  },

  treeLine(drag, over, before) {
    const line = document.createElement("div");
    line.dataset.treeLine = "";
    Object.assign(line.style, {
      position: "absolute",
      left: over.style.paddingLeft || "6px",
      right: "6px",
      height: "2px",
      borderRadius: "2px",
      background: "var(--pb-focus, #4f4bcc)",
      pointerEvents: "none",
      [before ? "top" : "bottom"]: "-1px",
    });
    over.appendChild(line);
    drag.line = line;
  },

  clearTreeMarks(drag) {
    drag.line?.remove();
    drag.line = null;
    drag.tree.querySelectorAll("[data-tree-into]").forEach((row) => delete row.dataset.treeInto);
  },

  treeUp(event) {
    const drag = this.treeDrag;
    if (!drag) return;
    if (drag.moved) this.treeTo(drag, event.clientX, event.clientY);
    const drop = drag.drop;
    this.endTree();
    if (!drag.moved) return this.treePressed(drag, event);
    if (!drop) return;

    this.swallow();
    this.pushEvent("tree_drop", { type: drag.type, id: drag.id, ...drop });
  },

  endTree() {
    const drag = this.treeDrag;
    if (!drag) return;
    this.treeDrag = null;
    this.clearTreeMarks(drag);
    delete drag.row.dataset.treeLifted;
    window.removeEventListener("pointermove", this.onTreeMove);
    window.removeEventListener("pointerup", this.onTreeUp);
    window.removeEventListener("pointercancel", this.onTreeCancel);
    window.removeEventListener("keydown", this.onTreeKeyCancel, true);
    this.hoverSoon();
  },

  // A tap fires the pointer's events too, and shows nothing.
  hoverOver(event) {
    const mouse = !event.pointerType || event.pointerType === "mouse";
    this.hoverRow("hoverPointed", mouse ? treeRowOf(event.target) : null);
  },

  // The pointer left the page: no other element takes it over.
  hoverOut(event) {
    if (!event.relatedTarget) this.hoverRow("hoverPointed", null);
  },

  // The focus a mouse press leaves on a row previews nothing, or the preview would stay as the
  // pointer goes.
  hoverFocus(event) {
    const row = treeRowOf(event.target);
    this.hoverRow("hoverFocused", row && event.target.matches(":focus-visible") ? row : null);
  },

  hoverBlur(event) {
    if (!event.relatedTarget) this.hoverRow("hoverFocused", null);
  },

  hoverAway() {
    this.hoverRow("hoverPointed", null);
    this.hoverRow("hoverFocused", null);
  },

  hoverRow(by, row) {
    if ((this[by] || null) === row) return;
    this[by] = row;
    this.hoverSoon();
  },

  // Many rows crossed in one frame are one write.
  hoverSoon() {
    this.hoverFrame ||= requestAnimationFrame(() => {
      this.hoverFrame = null;
      this.hoverPaint();
    });
  },

  // The pointer's row first, then the focused one. The marks are only ever added and taken away
  // here, so what is chosen is never touched.
  hoverPaint() {
    const carried =
      this.treeDrag?.moved || this.drag || this.piece || this.connecting || this.marquee;
    const row = carried
      ? null
      : [this.hoverPointed, this.hoverFocused].find((shown) => shown?.isConnected);
    const lit = new Set(row ? this.hoverParts(row.dataset.treeType, row.dataset.treeRow) : []);
    for (const el of this.hovered || []) if (!lit.has(el)) el.removeAttribute("data-hover-preview");
    for (const el of lit) el.setAttribute("data-hover-preview", "");
    this.hovered = lit;
  },

  hoverParts(type, id) {
    const byId = (kind, of) => document.getElementById(`pb-graph-${kind}-${of}`);
    if (type === "node") return [byId("node", id)].filter(Boolean);
    if (type === "container") return this.hoverInside(byId("container", id));
    const edge = byId("edge", id);
    if (!edge) return [];
    const end = (of) => (byId("node", of) ? [byId("node", of)] : this.hoverInside(byId("container", of)));
    const trunks = Array.from(this.el.querySelectorAll("[data-trunk-of]"));
    const shared = trunks.filter((trunk) => trunk.dataset.trunkOf.split(" ").includes(id));
    return [edge, ...shared, ...end(edge.dataset.from), ...end(edge.dataset.to)];
  },

  // A group with the groups inside it, at any depth; each lights its own steps (`group/card`).
  hoverInside(card) {
    if (!card) return [];
    const cards = Array.from(this.el.querySelectorAll("[data-card]"));
    const inside = new Map([[card.dataset.id, card]]);
    for (let found = true; found; ) {
      const more = cards.filter(
        (one) => inside.has(one.dataset.parent) && !inside.has(one.dataset.id),
      );
      more.forEach((one) => inside.set(one.dataset.id, one));
      found = more.length > 0;
    }
    return Array.from(inside.values());
  },

  hoverEnd() {
    if (this.hoverFrame) cancelAnimationFrame(this.hoverFrame);
    this.hoverFrame = this.hoverPointed = this.hoverFocused = null;
    this.hoverPaint();
  },

  // The chosen part's row scrolled to the middle of the Layers list, a frame after the patch that
  // unfolded its groups, and only when it is out of view: the page editor's Layers do the same.
  treeReveal(id) {
    if (!id) return;
    requestAnimationFrame(() => {
      const row = document.querySelector(`[data-graph-tree] [data-tree-row="${CSS.escape(id)}"]`);
      const list = row?.closest("[role=tree]");
      if (!list) return;
      const box = list.getBoundingClientRect();
      const at = row.getBoundingClientRect();
      if (at.top >= box.top && at.bottom <= box.bottom) return;
      const top = list.scrollTop + (at.top - box.top) - (list.clientHeight - at.height) / 2;
      list.scrollTo({ top: Math.max(0, top) });
    });
  },

  treeClick(event) {
    const pick = event.target.closest?.("[data-tree-pick]");
    const row = rowOf(pick);
    if (!row) return;
    const id = row.dataset.treeRow;
    const part = row.dataset.treeType === "node" || row.dataset.treeType === "container";

    if ((event.shiftKey || event.metaKey || event.ctrlKey) && part && this.treeEditable(row)) {
      event.stopPropagation();
      event.preventDefault();
      return this.toggleChosen(id);
    }
    if (part) {
      this.chosen.clear();
      this.paintChosen();
    }
    const card =
      row.dataset.treeType === "node"
        ? this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`)?.closest("[data-card]")
        : row.dataset.treeType === "container"
          ? this.card(id)
          : null;
    if (card) this.reveal(card.dataset.id);
  },

  treeEditable(row) {
    return row.closest("[data-graph-tree]")?.dataset.editable === "true";
  },

  // The name goes back a turn after the blur, never during it: a patch that removes the focused
  // field fires blur inside morphdom's removeChild, and taking the field out there throws.
  treeRename(row) {
    if (!row || row.dataset.treeType === "edge") return;
    const tree = row.closest("[data-graph-tree]");
    if (!tree) return;
    if (tree.dataset.editable !== "true") return void this.watching();
    const pick = row.querySelector("[data-tree-pick]");
    if (!pick || document.querySelector("[data-tree-rename]")) return;

    const { treeRow: id, treeType: type } = row.dataset;
    this.renameField(pick.getBoundingClientRect(), {
      id,
      type,
      label: row.dataset.treeLabel || "",
      back: () => document.querySelector(`[data-tree-row="${CSS.escape(id)}"]`)?.focus(),
    });
  },

  // A part renamed from anywhere on the page (`pb:graph-rename`, which a kind's Rename button
  // dispatches on the Inspector's name, `data-rename-id` and `data-rename-type`): the field opens
  // over that name at once, in the browser, with the focus in it, so nothing typed goes to a field
  // behind it while the page waits on the server.
  renameFrom(event) {
    const at = event.target?.closest?.("[data-rename-id]") || event.target;
    const id = event.detail?.id || at?.dataset?.renameId;
    const type = event.detail?.type || at?.dataset?.renameType;
    if (!id || !type || type === "edge" || this.watching()) return;
    if (document.querySelector("[data-tree-rename]")) return;
    this.renameField(at.getBoundingClientRect(), {
      id,
      type,
      label: event.detail?.label ?? at.dataset.renameLabel ?? at.textContent ?? "",
      back: () => null,
    });
  },

  // The floating name field over `rect`: Enter or leaving it pushes `tree_rename` (`type`, `id`,
  // `value`) when the name changed, Escape keeps the name; `back` puts the focus back after.
  renameField(rect, { id, type, label, back }) {
    const was = (label || "").trim();
    const input = document.createElement("input");
    input.type = "text";
    input.dataset.treeRename = id;
    input.value = label || "";
    input.maxLength = 200;
    input.className =
      "h-6 min-w-0 rounded-[6px] border border-(--pb-focus-glow) bg-(--pb-float) px-1.5 text-[12px] text-(--pb-text) outline-none";
    Object.assign(input.style, {
      position: "fixed",
      left: `${rect.left}px`,
      top: `${rect.top + (rect.height - 24) / 2}px`,
      width: `${Math.max(rect.width, 140)}px`,
      zIndex: "2147483000",
    });
    (document.querySelector("[data-role='pb-theme']") || document.body).append(input);
    input.focus();
    input.select();

    let done = false;
    const finish = (keep) => {
      if (done) return;
      done = true;
      window.removeEventListener("scroll", away, true);
      const value = input.value;
      input.remove();
      back();
      if (keep && value.trim() !== "" && value.trim() !== was)
        this.pushEvent("tree_rename", { type, id, value });
    };
    const away = (event) => event.target !== input && finish(true);
    window.addEventListener("scroll", away, true);
    input.addEventListener("keydown", (event) => {
      event.stopPropagation();
      if (event.key === "Enter") {
        event.preventDefault();
        finish(true);
      } else if (event.key === "Escape") {
        event.preventDefault();
        finish(false);
      }
    });
    input.addEventListener("blur", () => finish(true));
  },

  // A step moved with the keyboard, by the rules of a drag: a page that watches and a row the kind
  // keeps where it is say why, and the server refuses a place the step may not go to. Rows hidden by
  // the Find box would be counted wrong, so nothing moves while it holds words.
  treeStep(event, row) {
    if (event.key !== "ArrowUp" && event.key !== "ArrowDown") return;
    event.preventDefault();
    if (row.dataset.treeType !== "node") return;
    if (!this.treeEditable(row)) return void this.watching();

    const { treeRow: id, treeParent: parent, treeFixed: fixed } = row.dataset;
    if (fixed === "true") return this.treeFixed({ id });

    const tree = row.closest("[data-graph-tree]");
    if (tree.querySelector("[data-tree-filter]")?.value) return;

    const drop = this.treePlace(tree, row, parent, event.key === "ArrowUp" ? -1 : 1);
    if (!drop) return;
    const back = () => {
      const moved = document.querySelector(`[data-graph-tree] [data-tree-row="${CSS.escape(id)}"]`);
      if (moved && !moved.contains(document.activeElement)) moved.focus();
    };
    Promise.resolve(this.pushEvent("tree_drop", { type: "node", id, ...drop })).then(back, back);
  },

  // One place up or down among what the group holds, counted without the step itself, else the end
  // of the group drawn before (a null index is the end) or the start of the one after.
  treePlace(tree, row, parent, by) {
    const rows = Array.from(tree.querySelectorAll("[data-tree-row]"));
    const inside = rows.filter(
      (other) => other.dataset.treeType !== "edge" && other.dataset.treeParent === parent,
    );
    const index = inside.indexOf(row) + by;
    if (index >= 0 && index < inside.length) return { parent, index };

    const groups = rows.filter((other) => other.dataset.treeType === "container");
    const own = groups.findIndex((group) => group.dataset.treeRow === parent);
    const next =
      by < 0 ? groups[own - 1] : groups.find((group) => rows.indexOf(group) > rows.indexOf(row));
    return next && { parent: next.dataset.treeRow, index: by < 0 ? null : 0 };
  },

  treeDouble(event) {
    const row = rowOf(event.target);
    if (row && !event.target.closest("[data-tree-toggle]")) this.treeRename(row);
  },

  treeKey(event) {
    if ((event.metaKey || event.ctrlKey) && (event.code === "KeyF" || event.key === "f")) {
      const filter = document.querySelector("[data-graph-tree] [data-tree-filter]");
      if (!filter) return;
      event.preventDefault();
      filter.focus();
      filter.select();
      return;
    }

    const row = typed(event.target) ? null : rowOf(event.target);
    if (!row || event.metaKey || event.ctrlKey) return;
    if (event.altKey) return this.treeStep(event, row);
    const rows = Array.from(row.closest("[data-graph-tree]").querySelectorAll("[data-tree-row]"));
    const at = rows.indexOf(row);
    const editable = row.closest("[data-graph-tree]").dataset.editable === "true";
    const press = (selector) => row.querySelector(selector)?.click();

    switch (event.key) {
      case "ArrowDown":
      case "ArrowUp": {
        event.preventDefault();
        const next = rows[at + (event.key === "ArrowDown" ? 1 : -1)];
        if (next) {
          row.tabIndex = -1;
          next.tabIndex = 0;
          next.focus();
          next.querySelector("[data-tree-pick]")?.click();
        }
        break;
      }
      case "Escape":
        event.preventDefault();
        if (row.contains(document.activeElement)) document.activeElement.blur();
        this.pushEvent("select", {});
        break;
      case "ArrowRight":
        if (row.getAttribute("aria-expanded") === "false") press("[data-tree-toggle]");
        event.preventDefault();
        break;
      case "ArrowLeft":
        if (row.getAttribute("aria-expanded") === "true") press("[data-tree-toggle]");
        event.preventDefault();
        break;
      case "Enter":
        event.preventDefault();
        press("[data-tree-pick]");
        break;
      case "F2":
        event.preventDefault();
        this.treeRename(row);
        break;
      case "Delete":
      case "Backspace":
        if (!editable) return void this.watching();
        event.preventDefault();
        event.stopImmediatePropagation();
        this.pushEvent("ctx", {
          action: "remove",
          type: row.dataset.treeType,
          id: row.dataset.treeRow,
        });
        break;
      default:
    }
  },
};
