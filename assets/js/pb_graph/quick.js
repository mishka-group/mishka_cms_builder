// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// Quick add: a small search of the library, opened where a step is wanted. `PbGraph`
// (`../pb_graph.js`) mixes these in.
//
//   * A double press on the bare canvas opens it at the pointer; a pick there is a new container
//     at that point holding the step (`graph_quick_add`, `entry`, `x`, `y`).
//   * Tab with nothing focused, by a person who is not going through the page with Tab, opens it
//     beside the chosen container, and a pick is a new container after it, joined by a plain edge
//     (`graph_add_after`, `container`, `entry`); with nothing chosen it opens in the middle of the
//     view, as a double press there.
//   * The round "+" on an arrow (shown when the arrow is hovered or focused) opens it on the arrow,
//     and a pick goes between the two cards (`graph_insert`, `edge`, `entry`); the "+" by a card's
//     out port opens it after that card.
//
// The entries are asked of the server once a page (`graph_quick_entries`, the kind's library as
// the person may see it) and filtered here as they are typed. Up and Down move through them,
// Enter picks, Escape or a press outside closes it with nothing added.

const WIDTH = 248;

export const Quick = {
  // Opens the search at the screen point `x`, `y`, for `target`: `{x, y}` on the stage, `{edge}`
  // or `{after}`.
  async openQuick(x, y, target) {
    if (this.el.dataset.editable !== "true") return this.note(this.el.dataset.noteWatching);
    this.closeQuick();
    const pop = this.el.querySelector("[data-graph-quick]");
    if (!pop) return;

    const quick = { target, pop, active: 0, shown: [] };
    this.quick = quick;
    pop.replaceChildren();

    const input = document.createElement("input");
    input.type = "text";
    input.dataset.graphQuickFilter = "";
    input.setAttribute("aria-label", pop.dataset.placeholder || "Search");
    input.placeholder = pop.dataset.placeholder || "";
    input.autocomplete = "off";
    input.className =
      "h-8 w-full rounded-[9px] border border-(--pb-border) bg-(--pb-subtle) px-2.5 text-[12px] text-(--pb-text) outline-none focus:border-(--pb-focus-glow)";
    const list = document.createElement("div");
    list.setAttribute("role", "listbox");
    list.className = "mt-1.5 max-h-[260px] space-y-0.5 overflow-y-auto";
    pop.append(input, list);
    quick.input = input;
    quick.list = list;

    pop.hidden = false;
    const left = Math.min(x, window.innerWidth - WIDTH - 8);
    const top = Math.min(y, window.innerHeight - 320);
    pop.style.left = `${Math.max(8, left)}px`;
    pop.style.top = `${Math.max(8, top)}px`;

    input.addEventListener("input", () => this.drawQuick(quick));
    input.addEventListener("keydown", (event) => this.quickKey(event, quick));
    window.addEventListener("pointerdown", this.onQuickAway, true);
    input.focus();

    quick.entries = await this.quickEntries();
    if (this.quick === quick) this.drawQuick(quick);
  },

  async quickEntries() {
    if (this.entries) return this.entries;
    const reply = await Promise.resolve(this.pushEvent("graph_quick_entries", {})).catch(
      () => null,
    );
    if (Array.isArray(reply?.entries)) this.entries = reply.entries;
    return this.entries || [];
  },

  drawQuick(quick) {
    const needle = quick.input.value.trim().toLowerCase();
    quick.shown = (quick.entries || []).filter(
      (entry) =>
        needle === "" ||
        `${entry.label} ${entry.line || ""} ${entry.section || ""} ${entry.words || ""}`
          .toLowerCase()
          .includes(needle),
    );
    quick.active = 0;
    quick.list.replaceChildren(
      ...quick.shown.map((entry, index) => {
        const item = document.createElement("button");
        item.type = "button";
        item.setAttribute("role", "option");
        item.dataset.graphQuickEntry = entry.key;
        item.className =
          "flex w-full flex-col rounded-[8px] px-2 py-1.5 text-left aria-selected:bg-(--pb-focus-soft) aria-selected:text-(--pb-focus) hover:bg-(--pb-hover)";
        const label = document.createElement("span");
        label.className = "text-[12px] font-semibold";
        label.textContent = entry.label;
        item.append(label);
        if (entry.line) {
          const line = document.createElement("span");
          line.className = "text-[10.5px] text-(--pb-text-muted-2)";
          line.textContent = entry.line;
          item.append(line);
        }
        item.addEventListener("click", () => this.pickQuick(quick, index));
        return item;
      }),
    );
    if (quick.shown.length === 0) {
      const none = document.createElement("p");
      none.className = "py-3 text-center text-[11.5px] text-(--pb-text-muted-2)";
      none.textContent = quick.pop.dataset.empty || "";
      quick.list.append(none);
    }
    this.markQuick(quick);
  },

  markQuick(quick) {
    quick.list.querySelectorAll("[data-graph-quick-entry]").forEach((item, index) => {
      item.setAttribute("aria-selected", String(index === quick.active));
      if (index === quick.active) item.scrollIntoView?.({ block: "nearest" });
    });
  },

  quickKey(event, quick) {
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      const count = quick.shown.length;
      if (count === 0) return;
      quick.active = (quick.active + (event.key === "ArrowDown" ? 1 : count - 1)) % count;
      this.markQuick(quick);
    } else if (event.key === "Enter") {
      event.preventDefault();
      this.pickQuick(quick, quick.active);
    } else if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      this.closeQuick();
    }
  },

  pickQuick(quick, index) {
    const entry = quick.shown[index];
    if (!entry || this.quick !== quick) return;
    const { target } = quick;
    this.closeQuick();

    if (target.edge) this.pushEvent("graph_insert", { edge: target.edge, entry: entry.key });
    else if (target.after)
      this.pushEvent("graph_add_after", { container: target.after, entry: entry.key });
    else this.pushEvent("graph_quick_add", { entry: entry.key, x: target.x, y: target.y });
  },

  closeQuick() {
    const quick = this.quick;
    if (!quick) return;
    this.quick = null;
    this.tabbing = false;
    quick.pop.hidden = true;
    quick.pop.replaceChildren();
    window.removeEventListener("pointerdown", this.onQuickAway, true);
  },

  quickAway(event) {
    if (this.quick && !this.quick.pop.contains(event.target)) this.closeQuick();
  },

  quickDouble(event) {
    if (!this.background(event)) return;
    const at = this.stagePoint(event.clientX, event.clientY);
    this.openQuick(event.clientX, event.clientY, {
      x: Math.max(8, Math.round(at.x)),
      y: Math.max(8, Math.round(at.y)),
    });
  },

  quickPlus(event) {
    const plus = event.target.closest?.("[data-edge-plus], [data-port-plus]");
    if (!plus || !this.el.contains(plus)) return false;
    event.preventDefault();
    event.stopPropagation();
    const rect = plus.getBoundingClientRect();
    const target = plus.dataset.edgePlus
      ? { edge: plus.dataset.edgePlus }
      : { after: plus.dataset.portPlus };
    this.openQuick(rect.right + 6, rect.top, target);
    return true;
  },

  // Only with nothing focused (the page or the bare canvas), so Tab still moves focus from a
  // card, a step, a line, a port, a handle or a field. A person going through the page with Tab
  // goes on: past its last control nothing is focused either, until another key or a press.
  quickTab(event) {
    const going = this.tabbing;
    this.tabbing = event.key === "Tab" || (event.key === "Shift" && going);
    if (event.key !== "Tab" || event.shiftKey || event.metaKey || event.ctrlKey || event.altKey)
      return;
    if (this.quick || this.el.dataset.editable !== "true") return;
    const active = document.activeElement;
    if (going || (active && active !== document.body && active !== this.viewport())) return;
    event.preventDefault();

    const chosen =
      this.el.querySelector("[data-card][data-selected]") ||
      this.el.querySelector("[data-graph-node][data-selected]")?.closest("[data-card]");
    if (chosen) {
      const rect = chosen.getBoundingClientRect();
      return this.openQuick(rect.right + 12, rect.top, { after: chosen.dataset.id });
    }

    const rect = this.viewport().getBoundingClientRect();
    const [cx, cy] = [rect.left + rect.width / 2, rect.top + rect.height / 2];
    const at = this.stagePoint(cx, cy);
    this.openQuick(cx, cy, { x: Math.max(8, Math.round(at.x)), y: Math.max(8, Math.round(at.y)) });
  },
};
