// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// The right-press menu and the clipboard of the graph canvas. `PbGraph` (`../pb_graph.js`) mixes
// these in.
//
//   * A right press on a card, a node, an arrow (its wide line or its label), a row of the Layers
//     tree or the bare canvas opens the menu for it; a right press on an arrow chooses it too. An
//     arrow's menu also opens on a press on its line or its badge, on Enter or Space on its
//     focused line, on a long press on a phone or tablet, and once a line is drawn by hand
//     (`pb:graph-line-menu`, `id`). On a canvas only watched, a press on a line says why nothing
//     opens. An arrow's menu opens with which line it is (its `title`) and away from the group the
//     line comes out of where the window has room: the builder's items and those plugins add on
//     `builder:context:actions`, asked of the server for the part pressed
//     (`graph_ctx_menu`, `type` and `id`). The page's own menu never shows over the canvas.
//   * Copy, Cut, Paste and "Add a step here" are the hook's: Copy asks the server to keep the parts
//     (`graph_copy`, `ids`); the server keeps them and answers an opaque `clip` id with the counts,
//     which is all the page holds. Cut does the same, then removes them (`graph_remove`); Paste
//     sends the id back (`graph_paste`, `clip`, and the stage point last pointed at, or `into` the
//     chosen container for steps alone), and the server checks every step it adds. "Add a step here" opens the
//     quick add on the arrow, Rename turns the menu into a field (Enter or a press away keeps, Escape leaves),
//     Code chooses the part and opens the code drawer, Edit the condition chooses the arrow,
//     Group sends the parts chosen together when the pressed one is among them (`ids`).
//     Every other item is pushed as `ctx` (`action`, `type`, `id`, and the point on the canvas),
//     for the builder or the plugin that added it.
//   * ⌘C, ⌘X, ⌘V and ⌘D do the same on what is chosen (several parts chosen together, or the
//     one selected or pressed last), unless a text field has the keys.
//   * The menu's entries are the server's: an item (its builder icon and a bar on its left in the
//     line colour of the tone it makes when it names one, words, a muted word, a check mark and
//     its keys; Remove red only under the pointer or the focus), a section's title and a line
//     between sections. An item of a set of choices (`choice`, a line's kinds) is a radio item,
//     checked or not. The focus starts on the checked choice, else the first item; the arrow
//     keys, Home and End go through the items that can be pressed, Enter presses one. The menu
//     flips left or above when it would leave the window and scrolls inside itself.
//   * An item with several choices (`choices`, `id` and `label`) reads "Label ›" and opens a
//     submenu of them beside it, by a press, Enter or Right; past eight it has a search field.
//     Up, Down, Home and End go through its choices, Left or Escape closes it, and a pick runs the
//     item with that `choice`. An item with one choice runs with it at once.
//   * An item whose choices are colours (`as: "dots"`) is a row of dots under its words, each a
//     radio item named by its choice, the `picked` one checked with a mark; Up and Down reach the
//     row once, Left and Right go along it, and a press runs the item with that `choice`.
//   * An item that is a text field (`as: "field"`) names the line: Enter runs it with the words
//     as `name`, its choices are chips under it that run it with theirs, and on a line just drawn
//     (`fresh`) the focus starts in it. An item that picks a colour (`as: "colour"`) turns into
//     a colour field and a `#rrggbb` field; a pick, or Enter on a hex value, runs it with
//     `colour`. A colour of the line's own shows as one more dot in a row of dots.
//   * Escape, a press outside or a pick closes the menu; Escape and a pick give the focus back to
//     the line, the badge or the part it was opened from (a line pressed gives it to the line's
//     stop in its source card). Until the server's items come, Enter, Space and the arrow keys
//     go to the menu, so a key typed fast neither reopens it nor presses the line again. "Edit settings" also opens the left
//     panel when it is a drawer (a narrow window), so the Inspector shows.

const TEXT_FIELD = /^(INPUT|TEXTAREA|SELECT)$/;

// The keys a menu still asking the server for its items takes, so they never reopen it or press
// what is under it.
const LOADING_KEYS = ["Enter", " ", "ArrowDown", "ArrowUp", "Home", "End"];

// Past this many choices a submenu gets a search field.
const SEARCH_PAST = 8;

// How long a finger stays on a line before its menu opens, and how far it may move meanwhile.
const HOLD_MS = 500;
const HOLD_SLOP = 10;
const SVG = "http://www.w3.org/2000/svg";

// The entries left once some items are not shown (Paste with nothing copied): a title with no
// item under it goes, and so does a line at either end or next to another line.
function pruned(entries) {
  const kept = entries.filter(
    (entry, at) =>
      entry.kind !== "heading" || (entries[at + 1] && (entries[at + 1].kind || "item") === "item"),
  );
  return kept.filter(
    (entry, at) =>
      entry.kind !== "separator" ||
      (at > 0 && at < kept.length - 1 && kept[at - 1].kind !== "separator"),
  );
}

// The items the arrow keys go through: those that can be pressed, a menu's text field, and a
// row (of dots or of chips) once, by its checked button or its first.
function menuButtons(pop) {
  return Array.from(
    pop.querySelectorAll(
      "[data-graph-menu-item]:not([disabled]), [data-graph-menu-field]:not([disabled]), [data-graph-menu-row]",
    ),
  )
    .map((stop) =>
      stop.matches("[data-graph-menu-row]")
        ? stop.querySelector("[aria-checked=true]") || stop.querySelector("button:not([disabled])")
        : stop,
    )
    .filter(Boolean);
}

// Where `element` is among the menu's stops: a dot or a chip stands for its whole row.
function stopAt(stops, element) {
  const row = element?.closest?.("[data-graph-menu-row]");
  return stops.findIndex((stop) => stop === element || (row && row.contains(stop)));
}

// A colour typed as `#rrggbb` (or without its `#`), in lower case; `null` for anything else.
function hexOf(text) {
  const value = String(text || "").trim().toLowerCase();
  const hex = value.startsWith("#") ? value : `#${value}`;
  return /^#[0-9a-f]{6}$/.test(hex) ? hex : null;
}

// The choices of an open submenu the search leaves shown.
function subButtons(sub) {
  return Array.from(sub.querySelectorAll("[data-graph-submenu-item]:not([hidden])"));
}

// The next item the arrow keys, Home or End go to among `items`, from the one at `at`.
function stepped(items, at, key) {
  return {
    ArrowDown: (at + 1) % items.length,
    ArrowUp: (at + items.length - 1) % items.length,
    Home: 0,
    End: items.length - 1,
  }[key];
}

// A builder icon from its shapes (`[tag, attrs]` pairs on a 24 px grid), in its own room, or the
// room alone when the item names none, so every label starts at one place.
function glyph(shapes, className) {
  const room = document.createElement("span");
  room.className = className;
  room.setAttribute("aria-hidden", "true");
  if (!Array.isArray(shapes)) return room;
  const svg = document.createElementNS(SVG, "svg");
  for (const [name, value] of Object.entries({
    width: "14",
    height: "14",
    viewBox: "0 0 24 24",
    fill: "none",
    stroke: "currentColor",
    "stroke-width": "1.9",
    "stroke-linecap": "round",
    "stroke-linejoin": "round",
  }))
    svg.setAttribute(name, value);
  for (const [tag, attrs] of shapes) {
    const shape = document.createElementNS(SVG, tag);
    for (const [name, value] of Object.entries(attrs || {})) shape.setAttribute(name, value);
    svg.append(shape);
  }
  room.append(svg);
  return room;
}

function targetOf(el, root) {
  const row = el.closest?.("[data-tree-row]");
  if (row) return { type: row.dataset.treeType, id: row.dataset.treeRow, row };
  if (!root.contains(el)) return null;
  const node = el.closest("[data-graph-node]");
  if (node) return { type: "node", id: node.dataset.graphNode };
  const head = el.closest("[data-card]");
  if (head) return { type: "container", id: head.dataset.id };
  const edge = el.closest("[data-edge-hit], [data-label-for], [data-edge-plus]");
  if (edge)
    return {
      type: "edge",
      id: edge.dataset.edgeHit || edge.dataset.labelFor || edge.dataset.edgePlus,
    };
  if (el.closest("[data-graph-viewport]")) return { type: "canvas", id: null };
  return null;
}

export const clipKey = (kind) => `pb:clip:${kind}`;

// The signed copy this browser tab keeps for `kind`, from before a reload or from another document
// of the kind. The server took it back when the page opened.
export function keptClip(kind) {
  try {
    return window.sessionStorage.getItem(clipKey(kind));
  } catch {
    return null;
  }
}

export const Menu = {
  contextOpen(event) {
    const target = targetOf(event.target, this.el);
    if (!target) return;
    event.preventDefault();
    if (this.held && Date.now() - this.held < 800) return;
    if (this.el.dataset.editable !== "true") return this.note(this.el.dataset.noteWatching);
    this.closeMenu();
    this.closeQuick?.();
    if (target.type === "edge") this.pushEvent("select", { type: "edge", id: target.id });
    const at = this.stagePoint(event.clientX, event.clientY);
    this.openMenu(event.clientX, event.clientY, target, {
      x: Math.max(8, Math.round(at.x)),
      y: Math.max(8, Math.round(at.y)),
    });
  },

  // `x`, `y` is where the menu's corner goes; it flips left of `x`, and above `above` (or `y`),
  // when it would leave the window, and scrolls inside itself past its max height.
  async openMenu(x, y, target, point, above = y, from = null, fresh = false) {
    this.drawn = fresh ? target.id : null;
    const pop = this.el.querySelector("[data-graph-menu]");
    if (!pop) return;
    const menu = { target, point, pop, client: [x, y], from, fresh };
    this.menu = menu;
    pop.replaceChildren();
    pop.hidden = false;
    pop.style.left = `${Math.max(6, Math.min(x, window.innerWidth - 230))}px`;
    pop.style.top = `${Math.max(6, Math.min(y, window.innerHeight - 340))}px`;
    window.addEventListener("pointerdown", this.onMenuAway, true);
    window.addEventListener("keydown", this.onMenuKey, true);

    const { items, check } = await this.menuItems(target);
    if (this.menu !== menu) return;
    const pasteable = this.clip || keptClip(this.el.closest("[data-kind]")?.dataset.kind);
    const shown = pruned(items.filter((entry) => entry.key !== "paste" || pasteable));
    const title = shown.find((entry) => entry.kind === "title");
    if (title) pop.setAttribute("aria-label", title.label);
    else pop.removeAttribute("aria-label");
    for (const entry of shown) pop.append(this.menuEntry(menu, entry, check));
    menu.ready = true;
    this.placeMenu(pop, x, y, above, this.sourceBox(target));
    const buttons = menuButtons(pop);
    const chosen = buttons.find((button) =>
      button.matches("[data-graph-menu-item][role=menuitemradio][aria-checked=true]"),
    );
    const field = fresh && pop.querySelector("[data-graph-menu-field]:not([disabled])");
    if (field) {
      field.focus({ preventScroll: true });
      return field.select();
    }
    (chosen || buttons[0])?.focus({ preventScroll: true });
  },

  // Right of `x` and under `y` when it fits the window, else flipped left of `x` or above
  // `above`; of the places that fit, the first that leaves `avoid` (the group a line comes out
  // of) in view.
  placeMenu(pop, x, y, above, avoid = null) {
    const rect = pop.getBoundingClientRect();
    const width = rect.width || 0;
    const height = rect.height || 0;
    const places = [x, x - width].flatMap((left) => [y, above - height].map((top) => [left, top]));
    const fits = ([left, top]) =>
      left >= 6 &&
      top >= 6 &&
      left + width <= window.innerWidth - 6 &&
      top + height <= window.innerHeight - 6;
    const clear = ([left, top]) =>
      !avoid ||
      left >= avoid.right ||
      left + width <= avoid.left ||
      top >= avoid.bottom ||
      top + height <= avoid.top;
    const fitting = places.filter(fits);
    const [left, top] =
      fitting.find(clear) || fitting[0] || this.flipped(x, y, above, width, height);
    pop.style.left = `${Math.round(Math.max(6, left))}px`;
    pop.style.top = `${Math.round(Math.max(6, top))}px`;
  },

  flipped(x, y, above, width, height) {
    const left = x + width > window.innerWidth - 6 ? x - width : x;
    const top = y + height > window.innerHeight - 6 ? above - height : y;
    return [left, top];
  },

  // The box on the screen of the group a line comes out of, so its menu leaves it in view.
  sourceBox(target) {
    if (target.type !== "edge") return null;
    const from = this.el.querySelector(`[data-edge="${CSS.escape(target.id)}"]`)?.dataset.from;
    const rect = from && this.card(from)?.getBoundingClientRect();
    return rect && rect.width > 0 ? rect : null;
  },

  // One entry of the menu: a line between sections, a section's title, or an item with its icon,
  // its words, a muted word, its check mark and its keys. Every item carries its words as its
  // title, and an item that cannot be pressed (a note saying why) wraps its words, never cut.
  menuEntry(menu, entry, check) {
    if (entry.kind === "separator") {
      const line = document.createElement("div");
      line.setAttribute("role", "separator");
      line.dataset.graphMenuSeparator = "";
      line.className = "mx-1.5 my-1 h-px bg-(--pb-divider)";
      return line;
    }

    if (entry.kind === "title") {
      const title = document.createElement("div");
      title.setAttribute("role", "presentation");
      title.dataset.graphMenuTitle = "";
      title.className = "truncate px-2 pb-1 pt-1.5 text-[12px] font-bold text-(--pb-text)";
      title.textContent = entry.label;
      title.title = entry.label;
      return title;
    }

    if (entry.kind === "heading") {
      const heading = document.createElement("div");
      heading.setAttribute("role", "presentation");
      heading.dataset.graphMenuHeading = "";
      heading.className =
        "px-2 pb-0.5 pt-1.5 text-[10px] font-bold uppercase tracking-[0.08em] text-(--pb-text-faint)";
      heading.textContent = entry.label;
      return heading;
    }

    if (entry.as === "dots" && Array.isArray(entry.choices) && entry.choices.length > 0)
      return this.menuDots(menu, entry, check);
    if (entry.as === "field") return this.menuField(menu, entry);
    if (entry.as === "colour") return this.menuColour(menu, entry);

    const danger = entry.tone === "danger" || entry.danger;
    const button = document.createElement("button");
    button.type = "button";
    button.dataset.graphMenuItem = entry.key;
    const nested = Array.isArray(entry.choices) && entry.choices.length > 1;
    if (nested) {
      button.setAttribute("role", "menuitem");
      button.setAttribute("aria-haspopup", "menu");
      button.setAttribute("aria-expanded", "false");
    } else if (entry.choice) {
      button.setAttribute("role", "menuitemradio");
      button.setAttribute("aria-checked", entry.checked ? "true" : "false");
    } else if (entry.checked) {
      button.setAttribute("role", "menuitemcheckbox");
      button.setAttribute("aria-checked", "true");
    } else {
      button.setAttribute("role", "menuitem");
    }
    if (entry.disabled) {
      button.disabled = true;
      button.setAttribute("aria-disabled", "true");
    }
    const note = entry.disabled && !nested;
    button.title = entry.label;
    button.className = `relative flex w-full ${note ? "items-start" : "items-center"} gap-2.5 rounded-[8px] px-2 py-[6px] text-left text-[12px] font-semibold outline-none transition-colors disabled:cursor-not-allowed disabled:opacity-45 ${
      danger
        ? "text-(--pb-text-2) hover:bg-(--pb-danger-soft-3) hover:text-(--pb-danger-5) focus-visible:bg-(--pb-danger-soft-3) focus-visible:text-(--pb-danger-5)"
        : "text-(--pb-text-2) hover:bg-(--pb-focus-soft) hover:text-(--pb-focus) focus-visible:bg-(--pb-focus-soft) focus-visible:text-(--pb-focus)"
    }`;
    if (danger) button.dataset.danger = "";

    const icon = glyph(
      entry.icon,
      `grid size-4 flex-none place-items-center ${entry.colour ? "" : "opacity-70"}`,
    );
    button.append(icon);
    if (entry.colour) {
      icon.style.color = entry.colour;
      button.dataset.colour = entry.colour;
      const bar = document.createElement("span");
      bar.dataset.graphMenuBar = "";
      bar.setAttribute("aria-hidden", "true");
      bar.className = "absolute inset-y-1 left-0 w-[3px] rounded-full";
      bar.style.backgroundColor = entry.colour;
      button.append(bar);
    }
    const label = document.createElement("span");
    label.className = note
      ? "min-w-0 flex-1 whitespace-normal leading-snug"
      : "min-w-0 flex-1 truncate";
    label.textContent = entry.label;
    button.append(label);
    if (entry.meta) {
      const meta = document.createElement("span");
      meta.className = "max-w-[84px] flex-none truncate text-[11px] font-medium text-(--pb-text-faint)";
      meta.textContent = entry.meta;
      button.append(meta);
    }
    if (entry.checked && !nested)
      button.append(glyph(check, "grid size-4 flex-none place-items-center"));
    if (entry.shortcut) {
      const keys = document.createElement("kbd");
      keys.className =
        "flex-none rounded-[5px] border border-(--pb-border) bg-(--pb-subtle) px-1 py-px font-sans text-[10px] font-medium text-(--pb-text-muted-3)";
      keys.textContent = entry.shortcut;
      button.append(keys);
    }
    if (nested) {
      const more = document.createElement("span");
      more.setAttribute("aria-hidden", "true");
      more.dataset.graphMenuMore = "";
      more.className = "flex-none text-[13px] leading-none text-(--pb-text-faint)";
      more.textContent = "›";
      button.append(more);
    }
    button.addEventListener("click", () => {
      if (entry.disabled) return;
      if (nested) return this.openSub(menu, button, entry);
      this.pickMenu(menu, entry.key, entry.choices?.[0]?.id);
    });
    return button;
  },

  // An item whose choices are colours: its words over a row of dots, each a radio item named by
  // its choice in that choice's colour, the picked one checked with a mark, not only a ring.
  // Left and Right go along the row; a press, Enter or Space runs the item with that choice.
  menuDots(menu, entry, check) {
    const block = document.createElement("div");
    block.setAttribute("role", "presentation");
    block.className = "px-2 pb-1.5 pt-1";
    const title = document.createElement("div");
    title.className = "pb-1 text-[11px] font-semibold text-(--pb-text-muted)";
    title.textContent = entry.label;
    title.id = `pb-graph-menu-dots-${entry.key.replace(/[^a-zA-Z0-9_-]/g, "-")}`;
    const row = document.createElement("div");
    row.setAttribute("role", "group");
    row.setAttribute("aria-labelledby", title.id);
    row.dataset.graphMenuDots = entry.key;
    row.dataset.graphMenuRow = "";
    row.className = "flex flex-wrap items-center gap-1.5";
    for (const choice of entry.choices) {
      const picked = choice.id === entry.picked;
      const dot = document.createElement("button");
      dot.type = "button";
      dot.setAttribute("role", "menuitemradio");
      dot.setAttribute("aria-checked", picked ? "true" : "false");
      dot.setAttribute("aria-label", choice.label);
      dot.title = choice.label;
      dot.dataset.graphMenuDot = choice.id;
      if (entry.disabled) dot.disabled = true;
      dot.className =
        "grid size-6 place-items-center rounded-full border-2 border-(--pb-float) text-white outline-none ring-offset-1 ring-offset-(--pb-float) hover:ring-2 hover:ring-(--pb-border-hover) focus-visible:ring-2 focus-visible:ring-(--pb-focus) aria-checked:ring-2 aria-checked:ring-(--pb-text-3) disabled:opacity-45";
      dot.style.backgroundColor = choice.colour || "var(--pb-text-muted-3)";
      if (choice.ink) dot.style.color = choice.ink;
      if (picked) dot.append(glyph(check, "grid size-3.5 place-items-center"));
      dot.addEventListener("click", () => {
        if (!entry.disabled) this.pickMenu(menu, entry.key, choice.id);
      });
      row.append(dot);
    }
    block.append(title, row);
    return block;
  },

  // An item that is a text field (`as: "field"`): its words name the field, which opens with
  // `picked`; Enter runs the item with the words as `name`, and its choices are chips under it
  // that run it with their own words at once. Empty words run nothing and mark the field.
  menuField(menu, entry) {
    const block = document.createElement("div");
    block.setAttribute("role", "none");
    block.className = "flex flex-col gap-1.5 px-2 pb-1.5 pt-1";
    const input = document.createElement("input");
    input.type = "text";
    input.dataset.graphMenuField = entry.key;
    input.value = entry.picked || "";
    input.placeholder = entry.placeholder || "";
    input.maxLength = 200;
    input.autocomplete = "off";
    input.spellcheck = false;
    input.setAttribute("aria-label", entry.label);
    if (entry.disabled) input.disabled = true;
    input.className =
      "h-8 w-full rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-2.5 text-[12px] text-(--pb-text) outline-none placeholder:text-(--pb-text-faint) focus:border-(--pb-focus) aria-invalid:border-(--pb-danger-solid-2)";
    const run = (words) => {
      const name = String(words).trim();
      if (name === "" || entry.disabled) return input.setAttribute("aria-invalid", "true");
      this.pickMenu(menu, entry.key, null, { name });
    };
    input.addEventListener("input", () => input.removeAttribute("aria-invalid"));
    input.addEventListener("keydown", (event) => {
      if (event.key !== "Enter") return;
      event.preventDefault();
      run(input.value);
    });
    block.append(input);

    const chips = Array.isArray(entry.choices) ? entry.choices : [];
    if (chips.length > 0) {
      const row = document.createElement("div");
      row.setAttribute("role", "group");
      row.setAttribute("aria-label", entry.label);
      row.dataset.graphMenuRow = "";
      row.className = "flex flex-wrap gap-1";
      for (const choice of chips) {
        const chip = document.createElement("button");
        chip.type = "button";
        chip.setAttribute("role", "menuitem");
        chip.dataset.graphMenuChip = choice.id;
        if (entry.disabled) chip.disabled = true;
        chip.className =
          "inline-flex h-6 items-center gap-1.5 rounded-full border border-(--pb-border) bg-(--pb-subtle) px-2 text-[11px] font-semibold text-(--pb-text-2) outline-none hover:border-(--pb-focus) focus-visible:ring-2 focus-visible:ring-(--pb-focus) disabled:opacity-45";
        if (choice.colour) {
          const swatch = document.createElement("span");
          swatch.setAttribute("aria-hidden", "true");
          swatch.className = "size-2 flex-none rounded-full";
          swatch.style.backgroundColor = choice.colour;
          chip.append(swatch);
        }
        chip.append(choice.label);
        chip.addEventListener("click", () => run(choice.label));
        row.append(chip);
      }
      block.append(row);
    }
    return block;
  },

  // An item that picks a colour of its own (`as: "colour"`): a press turns it into a colour
  // field and a `#rrggbb` field, opening with `picked`. A pick in the colour field, or Enter on
  // a hex value, runs the item with that `colour`; a value that is no colour runs nothing and
  // marks the field. The colours reach the page only through `element.style`, never as markup.
  menuColour(menu, entry) {
    const button = document.createElement("button");
    button.type = "button";
    button.setAttribute("role", "menuitem");
    button.dataset.graphMenuItem = entry.key;
    if (entry.disabled) {
      button.disabled = true;
      button.setAttribute("aria-disabled", "true");
    }
    button.title = entry.label;
    button.className =
      "flex w-full items-center gap-2.5 rounded-[8px] px-2 py-[6px] text-left text-[12px] font-semibold text-(--pb-text-2) outline-none hover:bg-(--pb-focus-soft) hover:text-(--pb-focus) focus-visible:bg-(--pb-focus-soft) focus-visible:text-(--pb-focus) disabled:opacity-45";
    const swatch = document.createElement("span");
    swatch.setAttribute("aria-hidden", "true");
    swatch.className =
      "size-4 flex-none rounded-full border border-(--pb-border) bg-[conic-gradient(#e5484d,#f5a524,#30a46c,#0090ff,#8e4ec6,#e5484d)]";
    const own = hexOf(entry.picked);
    if (own) swatch.style.background = own;
    const label = document.createElement("span");
    label.className = "min-w-0 flex-1 truncate";
    label.textContent = entry.label;
    button.append(swatch, label);
    button.addEventListener("click", () => {
      if (!entry.disabled) button.replaceWith(this.colourField(menu, entry, own));
    });
    return button;
  },

  colourField(menu, entry, own) {
    const row = document.createElement("div");
    row.setAttribute("role", "group");
    row.setAttribute("aria-label", entry.label);
    row.dataset.graphMenuColourEdit = entry.key;
    row.className = "flex items-center gap-2 px-2 py-1";
    const wheel = document.createElement("input");
    wheel.type = "color";
    wheel.dataset.graphMenuColour = entry.key;
    wheel.value = own || "#8b87ea";
    wheel.setAttribute("aria-label", entry.label);
    wheel.className =
      "size-8 flex-none cursor-pointer rounded-[8px] border border-(--pb-border) bg-transparent p-0.5";
    const hex = document.createElement("input");
    hex.type = "text";
    hex.dataset.graphMenuField = entry.key;
    hex.dataset.graphMenuHex = "";
    hex.value = wheel.value;
    hex.maxLength = 7;
    hex.autocomplete = "off";
    hex.spellcheck = false;
    hex.placeholder = "#rrggbb";
    hex.setAttribute("aria-label", `${entry.label} (#rrggbb)`);
    hex.className =
      "h-8 min-w-0 flex-1 rounded-[9px] border border-(--pb-border) bg-(--pb-float) px-2.5 font-mono text-[12px] text-(--pb-text) outline-none focus:border-(--pb-focus) aria-invalid:border-(--pb-danger-solid-2)";
    const run = (value) => {
      const colour = hexOf(value);
      if (!colour) return hex.setAttribute("aria-invalid", "true");
      this.pickMenu(menu, entry.key, null, { colour });
    };
    wheel.addEventListener("input", () => {
      hex.value = wheel.value;
      hex.removeAttribute("aria-invalid");
    });
    wheel.addEventListener("change", () => run(wheel.value));
    hex.addEventListener("input", () => {
      hex.removeAttribute("aria-invalid");
      const colour = hexOf(hex.value);
      if (colour) wheel.value = colour;
    });
    hex.addEventListener("keydown", (event) => {
      if (event.key !== "Enter") return;
      event.preventDefault();
      run(hex.value);
    });
    row.append(wheel, hex);
    queueMicrotask(() => {
      hex.focus({ preventScroll: true });
      hex.select();
    });
    return row;
  },

  // The submenu of an item with several choices, beside it: one item a choice, a search field
  // over them past `SEARCH_PAST`, the focus on the field or the first choice. A pick runs the
  // item with that `choice`; Left or Escape closes it and gives the focus back to the item.
  openSub(menu, button, entry) {
    if (menu.sub?.button === button) return menu.sub.first();
    this.closeSub(menu);
    const sub = document.createElement("div");
    sub.dataset.graphSubmenu = entry.key;
    sub.setAttribute("role", "menu");
    sub.setAttribute("aria-label", entry.label);
    sub.className =
      "fixed z-[96] max-h-[min(60vh,360px)] w-[220px] overflow-y-auto overscroll-contain rounded-[13px] border border-(--pb-border) bg-(--pb-float) p-1.5 shadow-[0_18px_46px_rgba(20,18,26,.22)]";

    const field = entry.choices.length > SEARCH_PAST && document.createElement("input");
    if (field) {
      field.type = "search";
      field.dataset.graphSubmenuSearch = "";
      field.setAttribute("aria-label", this.el.dataset.sayFind || entry.label);
      field.placeholder = this.el.dataset.sayFind || "";
      field.autocomplete = "off";
      field.className =
        "mb-1 h-8 w-full rounded-[9px] border border-(--pb-border) bg-(--pb-subtle) px-2.5 text-[12px] text-(--pb-text) outline-none focus:border-(--pb-focus-glow)";
      field.addEventListener("input", () => {
        const needle = field.value.trim().toLowerCase();
        for (const item of sub.querySelectorAll("[data-graph-submenu-item]"))
          item.hidden = needle !== "" && !item.textContent.toLowerCase().includes(needle);
      });
      sub.append(field);
    }

    for (const choice of entry.choices) {
      const item = document.createElement("button");
      item.type = "button";
      item.setAttribute("role", "menuitem");
      item.dataset.graphSubmenuItem = choice.id;
      item.className =
        "flex w-full items-center rounded-[8px] px-2 py-[6px] text-left text-[12px] font-semibold text-(--pb-text-2) outline-none hover:bg-(--pb-focus-soft) hover:text-(--pb-focus) focus-visible:bg-(--pb-focus-soft) focus-visible:text-(--pb-focus)";
      const label = document.createElement("span");
      label.className = "min-w-0 flex-1 truncate";
      label.textContent = choice.label;
      item.title = choice.label;
      item.append(label);
      item.addEventListener("click", () => this.pickMenu(menu, entry.key, choice.id));
      sub.append(item);
    }

    menu.pop.append(sub);
    button.setAttribute("aria-expanded", "true");
    const rect = button.getBoundingClientRect();
    const width = sub.getBoundingClientRect().width || 220;
    const right = rect.right + 4 + width <= window.innerWidth - 6;
    sub.style.left = `${Math.round(Math.max(6, right ? rect.right + 4 : rect.left - 4 - width))}px`;
    sub.style.top = `${Math.round(Math.max(6, Math.min(rect.top - 6, window.innerHeight - 366)))}px`;

    menu.sub = {
      button,
      el: sub,
      field,
      first: () => (field || subButtons(sub)[0])?.focus({ preventScroll: true }),
    };
    menu.sub.first();
  },

  closeSub(menu) {
    const sub = menu?.sub;
    if (!sub) return;
    menu.sub = null;
    sub.el.remove();
    sub.button.setAttribute("aria-expanded", "false");
    sub.button.focus({ preventScroll: true });
  },

  // The keys inside a submenu: Up, Down, Home and End through its choices (Down from the search
  // field to the first), Left or Escape back to its item; the rest is the field's or the item's.
  subKey(event, sub) {
    const key = event.key;
    if (key === "Escape" || (key === "ArrowLeft" && document.activeElement !== sub.field)) {
      event.preventDefault();
      event.stopPropagation();
      return this.closeSub(this.menu);
    }
    if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(key)) return;
    if (document.activeElement === sub.field && (key === "Home" || key === "End")) return;
    const items = subButtons(sub.el);
    event.preventDefault();
    if (items.length === 0) return;
    const at = items.indexOf(document.activeElement);
    items[at < 0 && key === "ArrowUp" ? items.length - 1 : stepped(items, at, key)].focus();
  },

  // A press on an arrow's badge opens the arrow's menu under the badge: the same items a right
  // press on its line gives. A badge of an arrow not chosen yet chooses it too (its own
  // `phx-click` goes on).
  badgeMenu(event) {
    const badge = event.target.closest?.("[data-label-for]");
    if (!badge || !this.el.contains(badge)) return false;
    if (this.el.dataset.editable !== "true") {
      this.note(this.el.dataset.noteWatching);
      return false;
    }
    this.drawn = null;
    if (badge.dataset.chosen !== undefined) {
      event.preventDefault();
      event.stopPropagation();
    }
    if (this.menu?.target.id === badge.dataset.labelFor) {
      this.closeMenu();
      return true;
    }
    this.closeMenu();
    this.closeQuick?.();
    const rect = badge.getBoundingClientRect();
    const at = this.stagePoint(rect.left + rect.width / 2, rect.top + rect.height / 2);
    this.openMenu(
      rect.left,
      rect.bottom + 6,
      { type: "edge", id: badge.dataset.labelFor },
      { x: Math.max(8, Math.round(at.x)), y: Math.max(8, Math.round(at.y)) },
      rect.top - 6,
      badge,
    );
    return true;
  },

  // A press on a line opens its menu at the pointer, and lets its own `phx-click` choose it; a
  // second press on the same line closes it. A press that ended a drag, or one with Shift or ⌘
  // held, opens nothing.
  lineMenu(event) {
    const hit = event.target.closest?.("[data-edge-hit]");
    if (!hit || !this.el.contains(hit)) return false;
    if (this.el.dataset.editable !== "true") {
      this.note(this.el.dataset.noteWatching);
      return false;
    }
    this.drawn = null;
    if (event.defaultPrevented || event.shiftKey || event.metaKey || event.ctrlKey) return false;
    if (this.held && Date.now() - this.held < 800) return true;
    const id = hit.dataset.edgeHit;
    if (this.menu?.target.id === id) {
      this.closeMenu();
      return true;
    }
    this.openLine(id, event.clientX, event.clientY, this.lineStop(id));
    return true;
  },

  // Where the keyboard reaches the line `id`: its stop in its source card (`data-line-of`),
  // else its hit path.
  lineStop(id) {
    return this.el.querySelector(`[data-line-of="${CSS.escape(id)}"]`) || this.hit(id);
  },

  // The menu of the line `id` where its badge is, else at the middle of its line: for the
  // keyboard and for a line just drawn. `from` is the element the focus goes back to on Escape
  // and after a pick, the line's own stop when none is named.
  lineMenuAt(id, from = this.lineStop(id), fresh = false) {
    const badge = this.label(id);
    const rect = (badge || this.hit(id))?.getBoundingClientRect();
    if (!rect) return;
    const x = rect.left + rect.width / 2;
    const y = rect.top + rect.height / 2;
    this.openLine(id, badge ? rect.left : x, badge ? rect.bottom + 6 : y + 8, from, x, y, fresh);
  },

  openLine(id, x, y, from = null, atX = x, atY = y, fresh = false) {
    this.closeMenu();
    this.closeQuick?.();
    const at = this.stagePoint(atX, atY);
    this.openMenu(
      x,
      y,
      { type: "edge", id },
      { x: Math.max(8, Math.round(at.x)), y: Math.max(8, Math.round(at.y)) },
      y - 12,
      from,
      fresh,
    );
  },

  // Enter or Space on a focused line chooses it (`wireKey`) and opens its menu; the Space that
  // opened it is let go before an item is focused, so it never presses one.
  lineKey(hit, from = hit) {
    if (this.el.dataset.editable !== "true") return;
    const swallow = (event) => {
      if (event.key === " " || event.key === "Enter") event.preventDefault();
      window.removeEventListener("keyup", swallow, true);
    };
    window.addEventListener("keyup", swallow, true);
    this.lineMenuAt(hit.dataset.edgeHit, from);
  },

  // A finger held still on a line or its badge opens the line's menu where it is, and chooses
  // the line, as a right press does with a mouse.
  holdDown(event) {
    if (event.pointerType !== "touch" && event.pointerType !== "pen") return;
    const part = event.target.closest?.("[data-edge-hit], [data-label-for]");
    if (!part || !this.el.contains(part) || this.el.dataset.editable !== "true") return;
    this.holdEnd();
    const id = part.dataset.edgeHit || part.dataset.labelFor;
    const start = [event.clientX, event.clientY];
    const hold = { id, start, pointer: event.pointerId };
    hold.move = (moved) => {
      if (moved.pointerId !== hold.pointer) return;
      if (Math.hypot(moved.clientX - start[0], moved.clientY - start[1]) > HOLD_SLOP)
        this.holdEnd();
    };
    hold.end = () => this.holdEnd();
    hold.timer = setTimeout(() => {
      this.holdEnd();
      this.held = Date.now();
      this.pushEvent("select", { type: "edge", id });
      this.openLine(id, start[0], start[1]);
    }, HOLD_MS);
    this.hold = hold;
    window.addEventListener("pointermove", hold.move, true);
    window.addEventListener("pointerup", hold.end, true);
    window.addEventListener("pointercancel", hold.end, true);
  },

  holdEnd() {
    const hold = this.hold;
    if (!hold) return;
    this.hold = null;
    clearTimeout(hold.timer);
    window.removeEventListener("pointermove", hold.move, true);
    window.removeEventListener("pointerup", hold.end, true);
    window.removeEventListener("pointercancel", hold.end, true);
  },

  // Asked of the server with the part pressed, since an item may show for one part and not
  // another (a kind's "Make it Always" on a line that is Always already). The bare canvas has no
  // part, so its items are asked once a page.
  async menuItems({ type, id }) {
    this.menus ||= {};
    if (!id && this.menus[type]) return this.menus[type];
    const params = id ? { type, id } : { type };
    const reply = await Promise.resolve(this.pushEvent("graph_ctx_menu", params)).catch(
      () => null,
    );
    const answer = { items: Array.isArray(reply?.items) ? reply.items : [], check: reply?.check };
    if (!id) this.menus[type] = answer;
    return answer;
  },

  pickMenu(menu, action, choice, more = {}) {
    const { target, point, from } = menu;
    if (action === "rename") return this.renameIn(menu);
    this.closeMenu();
    if (action !== "insert") from?.focus?.({ preventScroll: true });
    const ids = target.id ? [target.id] : [];

    switch (action) {
      case "copy":
        return this.copy(ids);
      case "cut":
        return this.cut(ids);
      case "paste":
        return this.paste(point, target.type === "container" ? target.id : null);
      case "group": {
        const chosen = this.chosenIds();
        const ids = chosen.includes(target.id) ? chosen : [target.id];
        return this.pushEvent("ctx", { action, type: target.type, id: target.id, ids });
      }
      case "insert":
        return this.openQuick(menu.client[0], menu.client[1], { edge: target.id });
      case "condition":
        this.openPanel();
        return this.pushEvent("select", { type: "edge", id: target.id });
      case "code":
        this.pushEvent("select", { type: target.type, id: target.id });
        return this.pushEvent("toggle_code", {});
      default: {
        const params = { action, ...point };
        if (target.id) Object.assign(params, { type: target.type, id: target.id });
        if (choice) params.choice = choice;
        Object.assign(params, more);
        return this.pushEvent("ctx", params);
      }
    }
  },

  // The left panel, where the Inspector is, shown: a drawer on a narrow window opens only with
  // `data-open-library` on the editor's body. Set through LiveView's JS so a patch keeps it.
  openPanel() {
    const body = document.getElementById("pb-kind-body");
    if (!body) return;
    if (typeof this.js === "function") this.js().setAttribute(body, "data-open-library", "true");
    else body.setAttribute("data-open-library", "true");
  },

  renameIn(menu) {
    const { pop, target } = menu;
    const input = document.createElement("input");
    input.type = "text";
    input.dataset.graphRename = "";
    input.value = this.nameOf(target);
    input.maxLength = 200;
    input.className =
      "h-8 w-full rounded-[9px] border border-(--pb-focus-glow) bg-(--pb-float) px-2.5 text-[12px] text-(--pb-text) outline-none";
    pop.replaceChildren(input);
    input.focus();
    input.select();
    const was = input.value.trim();
    menu.rename = () => {
      const value = input.value;
      this.closeMenu();
      if (value.trim() !== "" && value.trim() !== was)
        this.pushEvent("ctx", { action: "rename", type: target.type, id: target.id, value });
    };
    input.addEventListener("keydown", (event) => {
      if (event.key === "Enter") {
        event.preventDefault();
        menu.rename();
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
        this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`)?.dataset.label ||
        this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`)?.textContent.trim() ||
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
    const line = event.target.closest?.("[data-label-for], [data-edge-hit]");
    if (line && (line.dataset.labelFor || line.dataset.edgeHit) === this.menu.target.id) return;
    if (this.menu.rename) return this.menu.rename();
    this.closeMenu();
  },

  menuKey(event) {
    if (!this.menu) return;
    if (this.menu.sub?.el.contains(document.activeElement))
      return this.subKey(event, this.menu.sub);
    const typing = TEXT_FIELD.test(document.activeElement?.tagName || "");
    if (typing && ["Home", "End", " ", "ArrowLeft", "ArrowRight"].includes(event.key)) return;
    const row = document.activeElement?.closest?.("[data-graph-menu-row]");
    if (row && (event.key === "ArrowRight" || event.key === "ArrowLeft")) {
      event.preventDefault();
      const dots = Array.from(row.querySelectorAll("button:not([disabled])"));
      const at = dots.indexOf(document.activeElement);
      const step = event.key === "ArrowRight" ? 1 : dots.length - 1;
      return dots[(at + step) % dots.length]?.focus();
    }
    const open = document.activeElement?.closest?.("[aria-haspopup=menu][data-graph-menu-item]");
    if (event.key === "ArrowRight" && open && this.menu.pop.contains(open)) {
      event.preventDefault();
      return open.click();
    }
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      const from = this.menu.from;
      this.closeMenu();
      from?.focus?.({ preventScroll: true });
      return;
    }
    if (!this.menu.ready && LOADING_KEYS.includes(event.key)) {
      event.preventDefault();
      event.stopImmediatePropagation();
      return;
    }
    if (!["ArrowDown", "ArrowUp", "Home", "End"].includes(event.key)) return;
    const items = menuButtons(this.menu.pop);
    if (items.length === 0) return;
    event.preventDefault();
    this.closeSub(this.menu);
    items[stepped(items, stopAt(items, document.activeElement), event.key)].focus();
  },

  // The server keeps the parts; the page keeps only the id it answered and the counts.
  async copy(ids) {
    if (ids.length === 0) return null;
    const reply = await Promise.resolve(this.pushEvent("graph_copy", { ids })).catch(() => null);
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
    return { x: Math.max(8, Math.round(at.x)), y: Math.max(8, Math.round(at.y)) };
  },

  chosenContainer() {
    return (
      this.el.querySelector("[data-card][data-selected]")?.dataset.id ||
      this.el.querySelector("[data-graph-node][data-selected]")?.closest("[data-card]")?.dataset.id ||
      null
    );
  },

  chosenIds() {
    if (this.chosen.size > 0) return [...this.chosen];
    const part = this.selectedPart();
    return part ? [part.id] : [];
  },

  clipKey(event) {
    if (!(event.metaKey || event.ctrlKey) || event.altKey || event.shiftKey) return;
    if (event.repeat) return;
    const target = event.target;
    if (target && (target.isContentEditable || TEXT_FIELD.test(target.tagName))) return;
    const key = (event.code || "").replace(/^Key/, "").toLowerCase() || event.key.toLowerCase();
    if (!["c", "x", "v", "d"].includes(key)) return;
    if (key !== "v" && this.chosenIds().length === 0) return;
    if (this.el.dataset.editable !== "true") return void (["x", "d"].includes(key) && this.watching());

    event.preventDefault();
    event.stopImmediatePropagation();
    if (key === "c") this.copy(this.chosenIds());
    else if (key === "x") this.cut(this.chosenIds());
    else if (key === "v") this.paste(null, null);
    else this.pushEvent("graph_duplicate", { ids: this.chosenIds() });
  },
};
