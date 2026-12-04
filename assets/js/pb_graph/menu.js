// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// The right-press menu and the clipboard of the graph canvas. `PbGraph` (`../pb_graph.js`) mixes
// these in.
//
//   * A right press on a card, a node, an arrow (its wide line or its label), a row of the Layers
//     tree or the bare canvas opens the menu for it, and so does a press on the chosen arrow's
//     badge: the builder's items and those plugins add on
//     `builder:context:actions`, asked of the server for the part pressed
//     (`graph_ctx_menu`, `type` and the part's `id`). The page's own menu never shows over the canvas.
//   * Copy, Cut, Paste and "Add a step here" are the hook's: Copy asks the server to keep the parts
//     (`graph_copy`, `ids`); the server keeps them and answers an opaque `clip` id with the counts,
//     which is all the page holds. Cut does the same, then removes them (`graph_remove`); Paste
//     sends the id back (`graph_paste`, `clip`, and the stage point last pointed at, or `into` the
//     chosen container for steps alone), and the server checks every step it adds. "Add a step here" opens the
//     quick add on the arrow, Rename turns the menu into a field (Enter keeps, Escape leaves),
//     Code chooses the part and opens the code drawer, Edit the condition chooses the arrow.
//     Every other item is pushed as `ctx` (`action`, `type`, `id`, and the point on the canvas),
//     for the builder or the plugin that added it.
//   * ⌘C, ⌘X, ⌘V and ⌘D do the same on what is chosen (several containers chosen together, or the
//     one selected), unless a text field has the keys.
//   * Escape or a press outside closes the menu.

const TEXT_FIELD = /^(INPUT|TEXTAREA|SELECT)$/;

function targetOf(el, root) {
  const row = el.closest?.("[data-tree-row]");
  if (row) return { type: row.dataset.treeType, id: row.dataset.treeRow, row };
  if (!root.contains(el)) return null;
  const node = el.closest("[data-graph-node]");
  if (node) return { type: "node", id: node.dataset.graphNode };
  const head = el.closest("[data-card]");
  if (head) return { type: "container", id: head.dataset.id };
  const edge = el.closest(
    "[data-edge-hit], [data-label-for], [data-edge-plus]",
  );
  if (edge)
    return {
      type: "edge",
      id:
        edge.dataset.edgeHit || edge.dataset.labelFor || edge.dataset.edgePlus,
    };
  if (el.closest("[data-graph-viewport]")) return { type: "canvas", id: null };
  return null;
}

export const Menu = {
  contextOpen(event) {
    const target = targetOf(event.target, this.el);
    if (!target) return;
    event.preventDefault();
    if (this.el.dataset.editable !== "true") return;
    this.closeMenu();
    this.closeQuick?.();
    const at = this.stagePoint(event.clientX, event.clientY);
    this.openMenu(event.clientX, event.clientY, target, {
      x: Math.max(8, Math.round(at.x)),
      y: Math.max(8, Math.round(at.y)),
    });
  },

  async openMenu(x, y, target, point) {
    const pop = this.el.querySelector("[data-graph-menu]");
    if (!pop) return;
    const menu = { target, point, pop, client: [x, y] };
    this.menu = menu;
    pop.replaceChildren();
    pop.hidden = false;
    pop.style.left = `${Math.max(6, Math.min(x, window.innerWidth - 230))}px`;
    pop.style.top = `${Math.max(6, Math.min(y, window.innerHeight - 340))}px`;
    window.addEventListener("pointerdown", this.onMenuAway, true);
    window.addEventListener("keydown", this.onMenuKey, true);

    const items = await this.menuItems(target);
    if (this.menu !== menu) return;
    for (const item of items) {
      if (item.key === "paste" && !this.clip) continue;
      const button = document.createElement("button");
      button.type = "button";
      button.dataset.graphMenuItem = item.key;
      button.className = `flex w-full items-center gap-2.5 rounded-[9px] px-2 py-[6px] text-left text-[11.5px] font-semibold ${
        item.danger
          ? "text-[#c0473d] hover:bg-[#fdf3f1]"
          : "text-[#3a382f] hover:bg-[#f2f1fc] hover:text-[#4f4bcc]"
      }`;
      const label = document.createElement("span");
      label.className = "flex-1 truncate";
      label.textContent = item.label;
      button.append(label);
      if (item.shortcut) {
        const keys = document.createElement("kbd");
        keys.className = "font-sans text-[10.5px] font-medium text-[#9a978f]";
        keys.textContent = item.shortcut;
        button.append(keys);
      }
      button.addEventListener("click", () => this.pickMenu(menu, item.key));
      pop.append(button);
    }
    pop.querySelector("button")?.focus({ preventScroll: true });
  },

  // A press on the chosen arrow's badge opens the arrow's menu under the badge: the same items a
  // right press on its line gives. A badge of an arrow not chosen yet chooses it (its own
  // `phx-click`).
  badgeMenu(event) {
    const badge = event.target.closest?.("[data-label-for][data-chosen]");
    if (
      !badge ||
      !this.el.contains(badge) ||
      this.el.dataset.editable !== "true"
    )
      return false;
    event.preventDefault();
    event.stopPropagation();
    if (this.menu?.target.id === badge.dataset.labelFor) {
      this.closeMenu();
      return true;
    }
    this.closeMenu();
    this.closeQuick?.();
    const rect = badge.getBoundingClientRect();
    const at = this.stagePoint(
      rect.left + rect.width / 2,
      rect.top + rect.height / 2,
    );
    this.openMenu(
      rect.left,
      rect.bottom + 6,
      { type: "edge", id: badge.dataset.labelFor },
      { x: Math.max(8, Math.round(at.x)), y: Math.max(8, Math.round(at.y)) },
    );
    return true;
  },

  // Asked of the server with the part pressed, since an item may show for one part and not
  // another (a kind's "Make it Always" on a line that is Always already). The bare canvas has no
  // part, so its items are asked once a page.
  async menuItems({ type, id }) {
    this.menus ||= {};
    if (!id && this.menus[type]) return this.menus[type];
    const params = id ? { type, id } : { type };
    const reply = await Promise.resolve(
      this.pushEvent("graph_ctx_menu", params),
    ).catch(() => null);
    const items = Array.isArray(reply?.items) ? reply.items : [];
    if (!id) this.menus[type] = items;
    return items;
  },

  pickMenu(menu, action) {
    const { target, point } = menu;
    if (action === "rename") return this.renameIn(menu);
    this.closeMenu();
    const ids = target.id ? [target.id] : [];

    switch (action) {
      case "copy":
        return this.copy(ids);
      case "cut":
        return this.cut(ids);
      case "paste":
        return this.paste(
          point,
          target.type === "container" ? target.id : null,
        );
      case "insert":
        return this.openQuick(menu.client[0], menu.client[1], {
          edge: target.id,
        });
      case "condition":
        return this.pushEvent("select", { type: "edge", id: target.id });
      case "code":
        this.pushEvent("select", { type: target.type, id: target.id });
        return this.pushEvent("toggle_code", {});
      default: {
        const params = { action, ...point };
        if (target.id)
          Object.assign(params, { type: target.type, id: target.id });
        return this.pushEvent("ctx", params);
      }
    }
  },

  renameIn(menu) {
    const { pop, target } = menu;
    const input = document.createElement("input");
    input.type = "text";
    input.dataset.graphRename = "";
    input.value = this.nameOf(target);
    input.maxLength = 200;
    input.className =
      "h-8 w-full rounded-[9px] border border-[#8b87ea] bg-white px-2.5 text-[12px] outline-none";
    pop.replaceChildren(input);
    input.focus();
    input.select();
    input.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault();
        const value = input.value;
        this.closeMenu();
        this.pushEvent("ctx", {
          action: "rename",
          type: target.type,
          id: target.id,
          value,
        });
      } else if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        this.closeMenu();
      }
    });
  },

  nameOf({ type, id, row }) {
    if (row) return row.dataset.treeLabel || "";
    if (type === "node")
      return (
        this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`)?.dataset
          .label ||
        this.el
          .querySelector(`[data-graph-node="${CSS.escape(id)}"]`)
          ?.textContent.trim() ||
        ""
      );
    if (type === "container") return this.card(id)?.dataset.label || "";
    return this.label(id)?.textContent.trim() || "";
  },

  closeMenu() {
    const menu = this.menu;
    if (!menu) return;
    this.menu = null;
    menu.pop.hidden = true;
    menu.pop.replaceChildren();
    window.removeEventListener("pointerdown", this.onMenuAway, true);
    window.removeEventListener("keydown", this.onMenuKey, true);
  },

  menuAway(event) {
    if (!this.menu || this.menu.pop.contains(event.target)) return;
    const badge = event.target.closest?.("[data-label-for][data-chosen]");
    if (badge?.dataset.labelFor === this.menu.target.id) return;
    this.closeMenu();
  },

  menuKey(event) {
    if (!this.menu) return;
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      this.closeMenu();
      return;
    }
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
    const items = Array.from(
      this.menu.pop.querySelectorAll("[data-graph-menu-item]"),
    );
    if (items.length === 0) return;
    event.preventDefault();
    const at = items.indexOf(document.activeElement);
    const next =
      (at + (event.key === "ArrowDown" ? 1 : items.length - 1)) % items.length;
    items[next].focus();
  },

  // The server keeps the parts; the page keeps only the id it answered and the counts.
  async copy(ids) {
    if (ids.length === 0) return null;
    const reply = await Promise.resolve(
      this.pushEvent("graph_copy", { ids }),
    ).catch(() => null);
    if (reply?.clip) this.clip = reply;
    return reply?.clip ? reply : null;
  },

  async cut(ids) {
    const clip = await this.copy(ids);
    if (clip) this.pushEvent("graph_remove", { ids });
  },

  paste(point, into) {
    const params = { ...(point || this.pointed()) };
    if (this.clip) params.clip = this.clip.clip;
    const chosen = into || this.chosenContainer();
    if (chosen && !this.clip?.containers) params.into = chosen;
    this.pushEvent("graph_paste", params);
  },

  pointed() {
    const viewport = this.viewport();
    let client = this.lastPointer;
    if (!client && viewport) {
      const rect = viewport.getBoundingClientRect();
      client = [rect.left + rect.width / 2, rect.top + rect.height / 2];
    }
    const at = this.stagePoint(...(client || [0, 0]));
    return {
      x: Math.max(8, Math.round(at.x)),
      y: Math.max(8, Math.round(at.y)),
    };
  },

  chosenContainer() {
    return (
      this.el.querySelector("[data-card][data-selected]")?.dataset.id ||
      this.el
        .querySelector("[data-graph-node][data-selected]")
        ?.closest("[data-card]")?.dataset.id ||
      null
    );
  },

  chosenIds() {
    if (this.chosen.size > 0) return [...this.chosen];
    const node = this.el.querySelector("[data-graph-node][data-selected]")
      ?.dataset.graphNode;
    const card = this.el.querySelector("[data-card][data-selected]")?.dataset
      .id;
    return [node || card].filter(Boolean);
  },

  clipKey(event) {
    if (!(event.metaKey || event.ctrlKey) || event.altKey || event.shiftKey)
      return;
    if (this.el.dataset.editable !== "true" || event.repeat) return;
    const target = event.target;
    if (target && (target.isContentEditable || TEXT_FIELD.test(target.tagName)))
      return;
    if (document.querySelector("[data-pb-modal]")) return;
    const key =
      (event.code || "").replace(/^Key/, "").toLowerCase() ||
      event.key.toLowerCase();
    if (!["c", "x", "v", "d"].includes(key)) return;
    if (key !== "v" && this.chosenIds().length === 0) return;

    event.preventDefault();
    event.stopImmediatePropagation();
    if (key === "c") this.copy(this.chosenIds());
    else if (key === "x") this.cut(this.chosenIds());
    else if (key === "v") this.paste(null, null);
    else this.pushEvent("graph_duplicate", { ids: this.chosenIds() });
  },
};
