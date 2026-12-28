// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";
import { nearestEdge } from "../js/pb_graph.js";

// The graph canvas with two cards and an arrow between them (its "+" too), a quick add and a menu
// box, and beside it a Layers tree with the two groups and a step.
function markup({ editable = true } = {}) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="${editable}" data-note-press-only="This is not dragged."
      data-new-name="New group 2" data-say-add="Add to {name}" data-say-move="Move to {name}"
      data-say-splice="Insert on this pipe">
      <p data-graph-note></p>
      <div id="quick" data-graph-quick data-placeholder="Search" data-empty="None" hidden></div>
      <div id="menu" data-graph-menu hidden></div>
      <div id="viewport" data-graph-viewport>
        <div id="stage" data-graph-stage data-zoom="100" data-w="1200" data-h="800">
          <svg>
            <path id="pipe" data-edge="p1" data-from="work" data-to="done"
              data-points="362,60 400,60 400,280 430,280" data-from-side="right"
              data-to-side="left" d="M362 60 H400 V280 H430"></path>
            <g id="plus" data-edge-plus="p1" role="button" tabindex="0"></g>
          </svg>
          <section id="work" data-card data-id="work" data-label="Work" data-x="100" data-y="40"
            style="left:100px; top:40px; width:262px; height:120px">
            <button id="grip" data-grip>Work</button>
            <button id="fetch" data-graph-node="fetch" data-label="Fetch">Fetch</button>
          </section>
          <section id="done" data-card data-id="done" data-label="Done" data-x="430" data-y="260"
            data-selected style="left:430px; top:260px; width:262px; height:120px">
            <button data-grip>Done</button>
          </section>
        </div>
      </div>
    </div>
    <div id="tree" data-graph-tree data-editable="${editable}">
      <input data-tree-filter />
      <div id="row-work" data-tree-row="work" data-tree-type="container" data-tree-label="Work"
        tabindex="0"><button data-tree-pick>Work</button></div>
      <div id="row-fetch" data-tree-row="fetch" data-tree-type="node" data-tree-parent="work"
        data-tree-label="Fetch" tabindex="-1"><button data-tree-pick>Fetch</button></div>
      <div id="row-done" data-tree-row="done" data-tree-type="container" data-tree-label="Done"
        tabindex="-1"><button data-tree-pick>Done</button></div>
    </div>
    <button id="entry" data-graph-entry="steps:log" draggable="true">Log</button>
    <button id="pressed" data-graph-entry="steps:name" draggable="false"
      data-drag-tip="Press it to name it.">Name</button>
    <button id="plain" data-graph-entry="steps:plain" draggable="false">Plain</button>`;

  document.getElementById("stage").getBoundingClientRect = () => ({ left: 0, top: 0 });
  document.getElementById("viewport").getBoundingClientRect = () => ({
    left: 0,
    top: 0,
    right: 800,
    bottom: 600,
    width: 800,
    height: 600,
  });
  document.getElementById("viewport").scrollTo = () => {};
  return document.getElementById("pb-graph");
}

const live = [];

function mount(el, replies = {}) {
  const pushed = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = el;
  hook.pushEvent = (event, payload) => {
    pushed.push([event, payload]);
    return Promise.resolve(replies[event] ? replies[event](payload) : { ok: true });
  };
  hook.handleEvent = () => {};
  hook.mounted();
  live.push(hook);
  return { hook, pushed };
}

const pointer = (type, x, y, extra = {}) =>
  new PointerEvent(type, { bubbles: true, button: 0, pointerId: 1, clientX: x, clientY: y, ...extra });

const $ = (id) => document.getElementById(id);
const settle = () => new Promise((resolve) => setTimeout(resolve, 0));
const named = (pushed, name) => pushed.filter(([event]) => event === name);

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  document.body.innerHTML = "";
  delete document.body.dataset.kind;
  window.sessionStorage.clear();
});

describe("nearestEdge", () => {
  const lines = [
    { id: "a", points: [[0, 0], [100, 0]] },
    { id: "b", points: [[0, 30], [100, 30], [100, 100]] },
  ];

  it("finds the arrow within reach, the nearest when two are", () => {
    expect(nearestEdge({ at: { x: 50, y: 8 }, lines, near: 10 })).toBe("a");
    expect(nearestEdge({ at: { x: 50, y: 22 }, lines, near: 10 })).toBe("b");
    expect(nearestEdge({ at: { x: 106, y: 60 }, lines, near: 10 })).toBe("b");
  });

  it("finds none out of reach", () => {
    expect(nearestEdge({ at: { x: 50, y: 15 }, lines, near: 10 })).toBe(null);
  });
});

describe("a piece held over an arrow", () => {
  it("lights the arrow, says so in the pill, and puts a library tile on it", () => {
    const { pushed } = mount(markup());

    $("entry").dispatchEvent(pointer("pointerdown", 900, 900));
    window.dispatchEvent(pointer("pointermove", 400, 150));
    expect($("pipe").dataset.splice).toBe("true");
    expect(document.querySelector("[data-graph-pill]").textContent).toBe("Insert on this pipe");

    window.dispatchEvent(pointer("pointerup", 400, 150));
    expect(named(pushed, "graph_insert")).toEqual([
      ["graph_insert", { edge: "p1", entry: "steps:log" }],
    ]);
    expect($("pipe").dataset.splice).toBeUndefined();
    expect(document.querySelector("[data-graph-pill]")).toBe(null);
  });

  it("draws the pill inside the theme box in the editor's inverse tokens", () => {
    mount(markup());
    const theme = document.createElement("div");
    theme.dataset.role = "pb-theme";
    document.body.append(theme);

    $("entry").dispatchEvent(pointer("pointerdown", 900, 900));
    window.dispatchEvent(pointer("pointermove", 400, 150));
    const pill = document.querySelector("[data-graph-pill]");

    expect(pill.parentElement).toBe(theme);
    expect(pill.style.background).toContain("var(--pb-inverse");
    expect(pill.style.color).toContain("var(--pb-on-inverse");

    window.dispatchEvent(pointer("pointerup", 400, 150));
    theme.remove();
  });

  it("says in the pill where a tile or a step lands: a group, or a new one on the stage", () => {
    const { pushed } = mount(markup());
    const pill = () => document.querySelector("[data-graph-pill]")?.textContent;

    $("entry").dispatchEvent(pointer("pointerdown", 900, 900));
    window.dispatchEvent(pointer("pointermove", 500, 300));
    expect(pill()).toBe("Add to Done");
    window.dispatchEvent(pointer("pointermove", 700, 500));
    expect(pill()).toBe("Add to New group 2");
    window.dispatchEvent(pointer("pointerup", 700, 500));
    expect(named(pushed, "graph_drop")).toEqual([
      ["graph_drop", { entry: "steps:log", x: 686, y: 486 }],
    ]);

    $("fetch").dispatchEvent(pointer("pointerdown", 200, 90));
    window.dispatchEvent(pointer("pointermove", 500, 300));
    expect(pill()).toBe("Move to Done");
    window.dispatchEvent(pointer("pointermove", 700, 500));
    expect(pill()).toBe(undefined);
  });

  it("puts a step dragged out of its card on it", () => {
    const { pushed } = mount(markup());

    $("fetch").dispatchEvent(pointer("pointerdown", 200, 90));
    window.dispatchEvent(pointer("pointermove", 404, 200));
    window.dispatchEvent(pointer("pointerup", 404, 200));

    expect(named(pushed, "graph_splice")).toEqual([["graph_splice", { edge: "p1", node: "fetch" }]]);
  });

  it("does nothing when Escape is pressed over the arrow", () => {
    const { pushed } = mount(markup());

    $("entry").dispatchEvent(pointer("pointerdown", 900, 900));
    window.dispatchEvent(pointer("pointermove", 400, 150));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    window.dispatchEvent(pointer("pointerup", 400, 150));

    expect(named(pushed, "graph_insert")).toEqual([]);
    expect($("pipe").dataset.splice).toBeUndefined();
  });
});

describe("a library tile carried to the viewport's edge", () => {
  it("scrolls nothing over the library, and only after two seconds held in the edge zone", () => {
    vi.useFakeTimers({ toFake: ["requestAnimationFrame", "cancelAnimationFrame"] });
    mount(markup());
    const viewport = $("viewport");
    viewport.scrollLeft = 300;

    $("entry").dispatchEvent(pointer("pointerdown", -200, 300));
    window.dispatchEvent(pointer("pointermove", -150, 300));
    for (let i = 0; i < 200; i++) vi.advanceTimersToNextFrame();
    expect(viewport.scrollLeft).toBe(300);

    window.dispatchEvent(pointer("pointermove", 10, 300));
    for (let i = 0; i < 100; i++) vi.advanceTimersToNextFrame();
    expect(viewport.scrollLeft).toBe(300);

    for (let i = 0; i < 40; i++) vi.advanceTimersToNextFrame();
    expect(viewport.scrollLeft).toBeLessThan(300);

    window.dispatchEvent(pointer("pointerup", 10, 300));
    vi.useRealTimers();
  });

  it("scrolls at once at any edge after it has been out on the canvas, and marks the edge", () => {
    vi.useFakeTimers({ toFake: ["requestAnimationFrame", "cancelAnimationFrame"] });
    mount(markup());
    const viewport = $("viewport");
    viewport.scrollLeft = 300;

    $("entry").dispatchEvent(pointer("pointerdown", -200, 300));
    window.dispatchEvent(pointer("pointermove", 10, 300));
    vi.advanceTimersToNextFrame();
    expect(viewport.dataset.edge).toBe("left");
    expect(viewport.dataset.edgeWait).toBe("");

    window.dispatchEvent(pointer("pointermove", 400, 300));
    for (let i = 0; i < 3; i++) vi.advanceTimersToNextFrame();
    expect(viewport.dataset.edge).toBeUndefined();

    window.dispatchEvent(pointer("pointermove", 10, 300));
    for (let i = 0; i < 3; i++) vi.advanceTimersToNextFrame();
    expect(viewport.scrollLeft).toBeLessThan(300);
    expect(viewport.dataset.edge).toBe("left");
    expect(viewport.dataset.edgeWait).toBeUndefined();

    window.dispatchEvent(pointer("pointerup", 10, 300));
    vi.advanceTimersToNextFrame();
    expect(viewport.dataset.edge).toBeUndefined();
    vi.useRealTimers();
  });
});

describe("a library tile that is only pressed", () => {
  const note = () => document.querySelector("[data-graph-note]");

  it("says so in its own words when carried a little, and the release presses nothing", () => {
    const { pushed } = mount(markup());
    let pressed = 0;
    document.addEventListener("click", () => pressed++);

    $("pressed").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 16, 12));
    expect(note().textContent).toBe("Press it to name it.");
    expect(note().dataset.shown).toBe("true");

    window.dispatchEvent(pointer("pointerup", 16, 12));
    $("pressed").click();
    expect(pressed).toBe(0);
    expect(pushed).toEqual([]);
  });

  it("says nothing for a press that did not travel, and the press goes through", () => {
    mount(markup());
    let pressed = 0;
    document.addEventListener("click", () => pressed++);

    $("pressed").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 11, 10));
    window.dispatchEvent(pointer("pointerup", 11, 10));
    $("pressed").click();

    expect(note().dataset.shown).toBeUndefined();
    expect(pressed).toBe(1);
  });

  it("falls back to the canvas's words when the tile has none", () => {
    mount(markup());

    $("plain").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 30, 10));

    expect(note().textContent).toBe("This is not dragged.");
  });
});

describe("quick add", () => {
  const replies = {
    graph_quick_entries: () => ({
      entries: [
        { key: "steps:log", label: "Write a log line" },
        { key: "steps:delay", label: "Wait", line: "Delay", words: "pause, sleep" },
      ],
    }),
  };

  it("draws its field and its entries in the editor's colour tokens", async () => {
    mount(markup(), replies);

    $("viewport").dispatchEvent(new MouseEvent("dblclick", { bubbles: true, clientX: 600, clientY: 500 }));
    await settle();
    const drawn = [
      $("quick").querySelector("input"),
      ...$("quick").querySelectorAll("[data-graph-quick-entry]"),
      ...$("quick").querySelectorAll("[data-graph-quick-entry] > *"),
    ].map((el) => el.className);

    expect(drawn.join(" ")).toContain("bg-(--pb-subtle)");
    expect(drawn.join(" ")).toContain("aria-selected:bg-(--pb-focus-soft)");
    expect(drawn.join(" ")).toContain("text-(--pb-text-muted-2)");
    expect(drawn.join(" ")).not.toMatch(/#[0-9a-f]{3,6}|bg-white/i);
  });

  it("opens at a double press on the bare canvas, narrows as it is typed, and Enter adds there", async () => {
    const { pushed } = mount(markup(), replies);

    $("viewport").dispatchEvent(new MouseEvent("dblclick", { bubbles: true, clientX: 600, clientY: 500 }));
    await settle();
    expect($("quick").hidden).toBe(false);
    expect($("quick").querySelectorAll("[data-graph-quick-entry]").length).toBe(2);

    const input = $("quick").querySelector("input");
    for (const words of ["SLEEP", "wai"]) {
      input.value = words;
      input.dispatchEvent(new Event("input"));
      expect($("quick").querySelectorAll("[data-graph-quick-entry]").length).toBe(1);
    }

    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    expect(named(pushed, "graph_quick_add")).toEqual([
      ["graph_quick_add", { entry: "steps:delay", x: 600, y: 500 }],
    ]);
    expect($("quick").hidden).toBe(true);
  });

  it("opens on an arrow's \"+\", and a pick goes on the arrow", async () => {
    const { pushed } = mount(markup(), replies);

    $("plus").dispatchEvent(new MouseEvent("click", { bubbles: true }));
    await settle();
    $("quick").querySelector("[data-graph-quick-entry]").click();

    expect(named(pushed, "graph_insert")).toEqual([
      ["graph_insert", { edge: "p1", entry: "steps:log" }],
    ]);
  });

  it("opens beside the chosen group on Tab, and a pick follows it", async () => {
    const { pushed } = mount(markup(), replies);

    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Tab", bubbles: true }));
    await settle();
    const input = $("quick").querySelector("input");
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));

    expect(named(pushed, "graph_add_after")).toEqual([
      ["graph_add_after", { container: "done", entry: "steps:delay" }],
    ]);
  });

  it("closes on Escape and on a press outside, with nothing added", async () => {
    const { pushed } = mount(markup(), replies);

    $("viewport").dispatchEvent(new MouseEvent("dblclick", { bubbles: true, clientX: 600, clientY: 500 }));
    await settle();
    $("quick")
      .querySelector("input")
      .dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect($("quick").hidden).toBe(true);

    $("viewport").dispatchEvent(new MouseEvent("dblclick", { bubbles: true, clientX: 600, clientY: 500 }));
    await settle();
    $("work").dispatchEvent(pointer("pointerdown", 150, 50));
    expect($("quick").hidden).toBe(true);
    expect(pushed.filter(([event]) => event.startsWith("graph_quick_add"))).toEqual([]);
  });

  it("is not offered to a watcher", async () => {
    mount(markup({ editable: false }), replies);
    $("viewport").dispatchEvent(new MouseEvent("dblclick", { bubbles: true, clientX: 600, clientY: 500 }));
    await settle();
    expect($("quick").hidden).toBe(true);
  });
});

describe("the right-press menu and the clipboard", () => {
  const replies = {
    graph_ctx_menu: ({ type }) => ({
      items:
        type === "canvas"
          ? [{ key: "paste", label: "Paste" }, { key: "tidy", label: "Tidy up" }]
          : [
              { key: "rename", label: "Rename" },
              { key: "copy", label: "Copy", shortcut: "⌘C" },
              { key: "paste", label: "Paste" },
              { key: "remove", label: "Remove", danger: true },
            ],
    }),
    graph_copy: () => ({ clip: "clip_k3j9x0aa", containers: 1, nodes: 1 }),
  };

  const menu = async (target, x = 150, y = 50) => {
    target.dispatchEvent(
      new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: x, clientY: y }),
    );
    await settle();
    return Array.from($("menu").querySelectorAll("[data-graph-menu-item]")).map(
      (item) => item.dataset.graphMenuItem,
    );
  };

  it("opens on a card with its items, Paste only once something was copied", async () => {
    mount(markup(), replies);
    expect(await menu($("grip"))).toEqual(["rename", "copy", "remove"]);
  });

  it("offers Paste after a reload, for the copy the browser tab kept of this kind", async () => {
    const el = markup();
    document.body.dataset.kind = "test.stage";
    window.sessionStorage.setItem("pb:clip:test.stage", "signed-1");
    const { pushed } = mount(el, replies);

    expect(await menu($("viewport"), 600, 500)).toEqual(["paste", "tidy"]);
    $("menu").querySelector("[data-graph-menu-item=paste]").click();
    expect(named(pushed, "graph_paste")).toEqual([["graph_paste", { x: 600, y: 500, into: "done" }]]);

    document.body.dataset.kind = "test.other";
    expect(await menu($("viewport"), 600, 500)).toEqual(["tidy"]);
  });

  it("asks the items with the part pressed, each time, and the bare canvas's once", async () => {
    const { pushed } = mount(markup(), replies);

    await menu($("grip"));
    await menu($("grip"));
    await menu($("viewport"), 600, 500);
    await menu($("viewport"), 600, 500);

    const asks = named(pushed, "graph_ctx_menu").map(([, params]) => params);
    expect(asks.filter((params) => params.type === "canvas")).toEqual([{ type: "canvas" }]);
    const parts = asks.filter((params) => params.type !== "canvas");
    expect(parts).toHaveLength(2);
    expect(parts.every((params) => typeof params.id === "string" && params.id !== "")).toBe(true);
  });

  it("copies, then pastes at the point the canvas was pressed", async () => {
    const { pushed } = mount(markup(), replies);

    await menu($("grip"));
    $("menu").querySelector("[data-graph-menu-item=copy]").click();
    await settle();
    expect($("menu").hidden).toBe(true);

    expect(await menu($("viewport"), 600, 500)).toEqual(["paste", "tidy"]);
    $("menu").querySelector("[data-graph-menu-item=paste]").click();

    expect(named(pushed, "graph_paste")).toEqual([
      ["graph_paste", { clip: "clip_k3j9x0aa", x: 600, y: 500 }],
    ]);
  });

  it("draws the rename field in the editor's colour tokens", async () => {
    mount(markup(), replies);
    await menu($("grip"));
    $("menu").querySelector("[data-graph-menu-item=rename]").click();
    const field = $("menu").querySelector("[data-graph-rename]");

    expect(field.className).toContain("bg-(--pb-float)");
    expect(field.className).toContain("border-(--pb-focus-glow)");
    expect(field.className).toContain("text-(--pb-text)");
    expect(field.className).not.toMatch(/#[0-9a-f]{3,6}|bg-white/i);
  });

  it("renames in place: Enter sends the name, Escape keeps the old one", async () => {
    const { pushed } = mount(markup(), replies);

    await menu($("grip"));
    $("menu").querySelector("[data-graph-menu-item=rename]").click();
    const input = $("menu").querySelector("[data-graph-rename]");
    expect(input.value).toBe("Work");
    input.value = "Do it";
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));

    expect(named(pushed, "ctx")).toEqual([
      ["ctx", { action: "rename", type: "container", id: "work", value: "Do it" }],
    ]);
  });

  it("keeps a name typed in the menu's field when the press goes elsewhere", async () => {
    const { pushed } = mount(markup(), replies);

    await menu($("grip"));
    $("menu").querySelector("[data-graph-menu-item=rename]").click();
    $("menu").querySelector("[data-graph-rename]").value = "Done fast";
    document.body.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));

    expect(named(pushed, "ctx")).toEqual([
      ["ctx", { action: "rename", type: "container", id: "work", value: "Done fast" }],
    ]);
    expect($("menu").hidden).toBe(true);
  });

  it("sends the builder's or a plugin's other items as ctx, with the point", async () => {
    const { pushed } = mount(markup(), replies);

    await menu($("viewport"), 600, 500);
    $("menu").querySelector("[data-graph-menu-item=tidy]").click();
    expect(named(pushed, "ctx")).toEqual([["ctx", { action: "tidy", x: 600, y: 500 }]]);
  });

  it("closes on Escape", async () => {
    mount(markup(), replies);
    await menu($("grip"));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    expect($("menu").hidden).toBe(true);
  });

  it("copies and duplicates the selected card with the keys, and leaves them to a text field", async () => {
    const { pushed } = mount(markup(), replies);

    window.dispatchEvent(new KeyboardEvent("keydown", { code: "KeyC", key: "c", metaKey: true }));
    window.dispatchEvent(new KeyboardEvent("keydown", { code: "KeyD", key: "d", metaKey: true }));
    expect(named(pushed, "graph_copy")).toEqual([["graph_copy", { ids: ["done"] }]]);
    expect(named(pushed, "graph_duplicate")).toEqual([["graph_duplicate", { ids: ["done"] }]]);

    const field = document.querySelector("[data-tree-filter]");
    field.dispatchEvent(
      new KeyboardEvent("keydown", { code: "KeyD", key: "d", metaKey: true, bubbles: true }),
    );
    expect(named(pushed, "graph_duplicate").length).toBe(1);
  });
});

describe("the right-press menu's look", () => {
  const box = [["path", { d: "M3 3h18v18H3z" }]];
  const replies = {
    graph_ctx_menu: () => ({
      check: [["path", { d: "M5 12l4 4 10-10" }]],
      items: [
        { kind: "heading", label: "Add" },
        { kind: "item", key: "paste", label: "Paste", icon: box, shortcut: "⌘V" },
        { kind: "separator" },
        { kind: "heading", label: "Arrange" },
        { kind: "item", key: "tidy", label: "Tidy up", icon: box, meta: "all" },
        { kind: "item", key: "snap", label: "Snap", checked: true },
        { kind: "item", key: "lock", label: "Lock", disabled: true },
        { kind: "separator" },
        { kind: "item", key: "fit", label: "Fit", icon: box, shortcut: "⇧1" },
        { kind: "separator" },
        { kind: "item", key: "remove", label: "Remove", icon: box, tone: "danger", shortcut: "⌫" },
      ],
    }),
  };

  const open = async (x = 600, y = 500) => {
    $("viewport").dispatchEvent(
      new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: x, clientY: y }),
    );
    await settle();
    return Array.from($("menu").children).map(
      (entry) =>
        entry.dataset.graphMenuItem ||
        (entry.dataset.graphMenuHeading !== undefined && `# ${entry.textContent}`) ||
        "---",
    );
  };

  it("draws titles, lines between sections, and leaves a title or a line with nothing under it", async () => {
    mount(markup(), replies);
    expect(await open()).toEqual(["# Arrange", "tidy", "snap", "lock", "---", "fit", "---", "remove"]);
  });

  it("draws each item's icon, muted word, check mark and keys, and Remove in red", async () => {
    mount(markup(), replies);
    await open();
    const item = (key) => $("menu").querySelector(`[data-graph-menu-item=${key}]`);

    expect(item("tidy").querySelector("svg path").getAttribute("d")).toBe("M3 3h18v18H3z");
    expect(item("tidy").textContent).toContain("all");
    expect(item("snap").getAttribute("role")).toBe("menuitemcheckbox");
    expect(item("snap").getAttribute("aria-checked")).toBe("true");
    expect(item("snap").querySelectorAll("svg")).toHaveLength(1);
    expect(item("fit").querySelector("kbd").textContent).toBe("⇧1");
    expect(item("remove").className).toContain("text-(--pb-danger-5)");
    expect(item("lock").disabled).toBe(true);
  });

  it("draws its titles, lines, items, hints and keys in the editor's colour tokens", async () => {
    mount(markup(), replies);
    await open();
    const drawn = Array.from($("menu").querySelectorAll("*"))
      .map((el) => el.getAttribute("class"))
      .join(" ");

    for (const token of [
      "bg-(--pb-divider)",
      "text-(--pb-text-faint)",
      "text-(--pb-text-2)",
      "hover:bg-(--pb-focus-soft)",
      "hover:text-(--pb-focus)",
      "border-(--pb-border)",
      "bg-(--pb-subtle)",
      "text-(--pb-text-muted-3)",
    ]) {
      expect(drawn).toContain(token);
    }
    expect(drawn).not.toMatch(/#[0-9a-f]{3,6}|bg-white/i);
  });

  it("goes through the items it can press with the arrows, Home and End, skipping one that is off", async () => {
    const { pushed } = mount(markup(), replies);
    await open();
    const key = (name) => window.dispatchEvent(new KeyboardEvent("keydown", { key: name }));
    const focused = () => document.activeElement.dataset.graphMenuItem;

    expect(focused()).toBe("tidy");
    key("ArrowDown");
    key("ArrowDown");
    expect(focused()).toBe("fit");
    key("End");
    expect(focused()).toBe("remove");
    key("Home");
    expect(focused()).toBe("tidy");
    key("ArrowUp");
    expect(focused()).toBe("remove");

    $("menu").querySelector("[data-graph-menu-item=lock]").click();
    expect(named(pushed, "ctx")).toEqual([]);
  });

  it("flips left and above the pointer when it would leave the window", async () => {
    mount(markup(), replies);
    $("menu").getBoundingClientRect = () => ({ width: 232, height: 300 });
    await open(window.innerWidth - 20, window.innerHeight - 20);

    expect($("menu").style.left).toBe(`${window.innerWidth - 20 - 232}px`);
    expect($("menu").style.top).toBe(`${window.innerHeight - 20 - 300}px`);
  });
});

describe("the Layers tree", () => {
  it("carries a step row into a group row, one tree_drop", () => {
    const { pushed } = mount(markup());
    document.elementFromPoint = () => $("row-done");
    $("row-done").getBoundingClientRect = () => ({ top: 60, height: 30, left: 0, right: 200 });

    $("row-fetch").dispatchEvent(pointer("pointerdown", 20, 45));
    window.dispatchEvent(pointer("pointermove", 20, 75));
    expect($("row-done").dataset.treeInto).toBe("true");
    window.dispatchEvent(pointer("pointerup", 20, 75));

    expect(named(pushed, "tree_drop")).toEqual([
      ["tree_drop", { type: "node", id: "fetch", parent: "done", index: 0 }],
    ]);
  });

  it("leaves a row the kind keeps in place where it is", () => {
    const { pushed } = mount(markup());
    $("row-fetch").dataset.treeFixed = "true";
    document.elementFromPoint = () => $("row-done");
    $("row-done").getBoundingClientRect = () => ({ top: 60, height: 30, left: 0, right: 200 });

    $("row-fetch").dispatchEvent(pointer("pointerdown", 20, 45));
    window.dispatchEvent(pointer("pointermove", 20, 75));
    window.dispatchEvent(pointer("pointerup", 20, 75));

    expect($("row-done").dataset.treeInto).toBe(undefined);
    expect(named(pushed, "tree_drop")).toEqual([]);
  });

  it("renames a row on a double press: Enter sends, Escape keeps", () => {
    const { pushed } = mount(markup());

    $("row-fetch").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    const input = document.querySelector("[data-tree-rename]");
    input.value = "Fetch it";
    input.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));
    expect(named(pushed, "tree_rename")).toEqual([
      ["tree_rename", { type: "node", id: "fetch", value: "Fetch it" }],
    ]);

    $("row-work").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    const again = document.querySelector("[data-tree-rename]");
    again.value = "Other";
    again.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect(named(pushed, "tree_rename").length).toBe(1);
  });

  it("draws the rename field in the editor's colour tokens, inside the theme box", () => {
    mount(markup());
    const theme = document.createElement("div");
    theme.dataset.role = "pb-theme";
    document.body.append(theme);

    $("row-fetch").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    const input = document.querySelector("[data-tree-rename]");

    expect(input.parentElement).toBe(theme);
    expect(input.className).toContain("bg-(--pb-float)");
    expect(input.className).toContain("border-(--pb-focus-glow)");
    expect(input.className).not.toMatch(/#[0-9a-f]{3,6}|bg-white/i);
    theme.remove();
  });

  it("keeps the field and what was typed when a patch redraws the row, and leaving it sends", () => {
    const { pushed } = mount(markup());

    $("row-fetch").dispatchEvent(new MouseEvent("dblclick", { bubbles: true }));
    const input = document.querySelector("[data-tree-rename]");
    input.value = "Fetched";
    $("row-fetch").replaceWith($("row-fetch").cloneNode(true));

    expect(input.isConnected).toBe(true);
    input.dispatchEvent(new FocusEvent("blur"));

    expect(named(pushed, "tree_rename")).toEqual([
      ["tree_rename", { type: "node", id: "fetch", value: "Fetched" }],
    ]);
    expect(document.querySelector("[data-tree-rename]")).toBe(null);
  });

  it("moves the focus with the arrow keys and removes with Delete", () => {
    const { pushed } = mount(markup());
    $("row-work").focus();

    $("row-work").dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(document.activeElement).toBe($("row-fetch"));

    $("row-fetch").dispatchEvent(new KeyboardEvent("keydown", { key: "Delete", bubbles: true }));
    expect(named(pushed, "ctx")).toEqual([["ctx", { action: "remove", type: "node", id: "fetch" }]]);
  });

  it("answers the keys from a row's own button too: an arrow chooses the next row, Escape none", () => {
    const { pushed } = mount(markup());
    const picked = [];
    $("row-fetch").querySelector("[data-tree-pick]").onclick = () => picked.push("fetch");
    const pick = $("row-work").querySelector("[data-tree-pick]");
    pick.focus();

    pick.dispatchEvent(new KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }));
    expect(document.activeElement).toBe($("row-fetch"));
    expect(picked).toEqual(["fetch"]);

    $("row-fetch").dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect(named(pushed, "select")).toEqual([["select", {}]]);
  });

  it("a press let go after a patch redrew its row still chooses the row it started on", () => {
    const { pushed } = mount(markup());

    $("row-fetch").dispatchEvent(pointer("pointerdown", 20, 45));
    $("row-fetch").replaceWith($("row-fetch").cloneNode(true));
    window.dispatchEvent(pointer("pointerup", 20, 45));

    expect(named(pushed, "tree_select")).toEqual([["tree_select", { type: "node", id: "fetch" }]]);
  });

  it("puts the cursor in the filter on ⌘F", () => {
    mount(markup());
    document.body.dispatchEvent(
      new KeyboardEvent("keydown", { code: "KeyF", key: "f", metaKey: true, bubbles: true }),
    );
    expect(document.activeElement).toBe(document.querySelector("[data-tree-filter]"));
  });
});
