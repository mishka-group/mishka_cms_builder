// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";

// A pipe from "work" to "done" with its ringed ends (a kind with `ends: :dots`), its badge (chosen
// or not), a port, a fixed Layers row and the canvas's own window, as `GraphCanvas` draws them.
function markup({ chosen = true } = {}) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true"
      data-note-tree-fixed="This step stays where it is."
      data-ask-remove-many="Remove these {count} groups? Undo brings them back.">
      <p data-graph-note role="status" aria-live="polite"></p>
      <div data-graph-quick hidden></div>
      <div data-graph-menu role="menu" hidden></div>
      <div id="ask" data-graph-ask role="alertdialog" data-keep="Keep them" data-remove="Remove" hidden></div>
      <div id="viewport" data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div id="stage" data-graph-stage data-zoom="100" data-w="1200" data-h="800">
          <svg>
            <path id="pipe" data-edge="p1" data-from="work" data-to="done"
              data-points="370,100 400,100 400,300 430,300" data-from-side="right"
              data-to-side="left" d="M370 100 H400 V300 H430"></path>
            <path id="hit" data-edge-hit="p1" d="M370 100 H400 V300 H430"></path>
          </svg>
          <button id="badge" type="button" data-label-for="p1" ${chosen ? "data-chosen" : ""}
            style="left: 400px; top: 200px">If approved</button>
          <section id="work" data-card data-id="work" data-end="work" data-x="100" data-y="40"
            style="width:270px;height:120px">
            <button id="grip" data-grip>Work</button>
            <span id="port" data-port="right" data-port-of="work" data-port-y="22" role="button" tabindex="0">
              <span data-port-dot></span>
            </span>
            <span id="stop" data-line-of="p1" role="button" tabindex="0" class="sr-only"></span>
          </section>
          <section id="done" data-card data-id="done" data-end="done" data-x="430" data-y="260"
            style="width:270px;height:120px">
            <button data-grip>Done</button>
          </section>
          <svg id="ends">
            <circle id="dot-from" data-edge-dot="p1" data-dot-end="from" cx="370" cy="100"></circle>
            <circle id="dot-to" data-edge-dot="p1" data-dot-end="to" cx="430" cy="300"></circle>
          </svg>
        </div>
      </div>
    </div>
    <ul data-graph-tree data-editable="true">
      <li id="row-trigger" data-tree-row="trigger" data-tree-type="node" data-tree-fixed="true">Trigger</li>
    </ul>`;

  document.getElementById("stage").getBoundingClientRect = () => ({ left: 0, top: 0 });
  document.getElementById("viewport").scrollTo = () => {};
  document.getElementById("badge").getBoundingClientRect = () => ({
    left: 360,
    top: 190,
    right: 440,
    bottom: 214,
    width: 80,
    height: 24,
  });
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
  const handlers = {};
  hook.handleEvent = (event, handler) => (handlers[event] = handler);
  hook.mounted();
  live.push(hook);
  return { hook, pushed, handlers };
}

const $ = (id) => document.getElementById(id);
const settle = () => new Promise((resolve) => setTimeout(resolve, 0));
const named = (pushed, name) => pushed.filter(([event]) => event === name);
const pointer = (type, x, y) =>
  new PointerEvent(type, { bubbles: true, button: 0, clientX: x, clientY: y });
const menu = () => document.querySelector("[data-graph-menu]");

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  document.body.innerHTML = "";
});

describe("the chosen pipe's badge", () => {
  const replies = {
    graph_ctx_menu: () => ({
      items: [
        { key: "pipe_kind:failure", label: "Make it the failure path" },
        { key: "remove", label: "Remove", danger: true },
      ],
    }),
  };

  it("a press opens the line's menu under the badge, and a pick is pushed for that line", async () => {
    const { pushed } = mount(markup(), replies);

    $("badge").click();
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toEqual([
      ["graph_ctx_menu", { type: "edge", id: "p1" }],
    ]);
    expect(menu().hidden).toBe(false);
    expect(menu().style.left).toBe("360px");
    expect(menu().style.top).toBe("220px");
    expect(named(pushed, "select")).toEqual([]);

    menu().querySelector("[data-graph-menu-item='pipe_kind:failure']").click();
    expect(named(pushed, "ctx")).toEqual([
      ["ctx", { action: "pipe_kind:failure", type: "edge", id: "p1", x: 400, y: 202 }],
    ]);
    expect(menu().hidden).toBe(true);
  });

  it("a second press on the badge closes its menu", async () => {
    mount(markup(), replies);

    $("badge").click();
    await settle();
    $("badge").dispatchEvent(pointer("pointerdown", 400, 200));
    $("badge").click();

    expect(menu().hidden).toBe(true);
  });

  it("the badge of a pipe not chosen opens its menu too, and lets its own press choose it", async () => {
    const { pushed } = mount(markup({ chosen: false }), replies);
    let chose = false;
    document.addEventListener("click", () => (chose = true), { once: true });

    $("badge").click();
    await settle();

    expect(menu().hidden).toBe(false);
    expect(named(pushed, "graph_ctx_menu")).toEqual([
      ["graph_ctx_menu", { type: "edge", id: "p1" }],
    ]);
    expect(chose).toBe(true);
  });

  it("a right press on the badge opens the same menu", async () => {
    const { pushed } = mount(markup({ chosen: false }), replies);

    $("badge").dispatchEvent(
      new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 400, clientY: 200 }),
    );
    await settle();

    expect(menu().hidden).toBe(false);
    expect(named(pushed, "graph_ctx_menu")).toEqual([
      ["graph_ctx_menu", { type: "edge", id: "p1" }],
    ]);
  });
});

describe("a pipe's line", () => {
  const replies = {
    graph_ctx_menu: () => ({
      items: [
        { kind: "heading", label: "Pipe kind" },
        { key: "pipe_kind:success", label: "Make it the success path", colour: "#15803d" },
        { key: "pipe_kind:failure", label: "Make it the failure path", colour: "#dc2626" },
        { kind: "separator" },
        { key: "remove", label: "Remove", danger: true },
      ],
    }),
  };
  const touch = (type, x, y) =>
    new PointerEvent(type, { bubbles: true, button: 0, clientX: x, clientY: y, pointerType: "touch" });

  it("a press opens its menu at the pointer, lets its own press choose it, and a second press closes it", async () => {
    const { pushed } = mount(markup({ chosen: false }), replies);
    let chose = false;
    document.addEventListener("click", () => (chose = true), { once: true });

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();

    expect(chose).toBe(true);
    expect(named(pushed, "graph_ctx_menu")).toEqual([
      ["graph_ctx_menu", { type: "edge", id: "p1" }],
    ]);
    expect(menu().hidden).toBe(false);
    expect(menu().querySelector("[data-graph-menu-heading]").textContent).toBe("Pipe kind");

    menu().querySelector("[data-graph-menu-item='pipe_kind:success']").click();
    expect(named(pushed, "ctx")).toEqual([
      ["ctx", { action: "pipe_kind:success", type: "edge", id: "p1", x: 395, y: 150 }],
    ]);

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();
    $("hit").dispatchEvent(pointer("pointerdown", 395, 150));
    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    expect(menu().hidden).toBe(true);
  });

  it("an item that makes a line of a tone shows that tone's colour", async () => {
    mount(markup(), replies);

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();

    const failure = menu().querySelector("[data-graph-menu-item='pipe_kind:failure']");
    expect(failure.dataset.colour).toBe("#dc2626");
    expect(failure.querySelector("span").style.color).not.toBe("");
    expect(menu().querySelector("[data-graph-menu-item='remove']").dataset.colour).toBeUndefined();
  });

  it("a press with Shift held, or on a canvas only watched, opens nothing", async () => {
    const watched = markup();
    watched.dataset.editable = "false";
    const { pushed } = mount(watched, replies);

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();
    expect(named(pushed, "graph_ctx_menu")).toEqual([]);

    watched.dataset.editable = "true";
    $("hit").dispatchEvent(
      new MouseEvent("click", { bubbles: true, shiftKey: true, clientX: 395, clientY: 150 }),
    );
    await settle();
    expect(named(pushed, "graph_ctx_menu")).toEqual([]);
  });

  it("a line just drawn opens its menu under its badge", async () => {
    const { pushed, handlers } = mount(markup(), replies);

    handlers["pb:graph-line-menu"]({ id: "p1" });
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toEqual([
      ["graph_ctx_menu", { type: "edge", id: "p1" }],
    ]);
    expect(menu().style.left).toBe("360px");
    expect(menu().style.top).toBe("220px");
  });

  describe("held with a finger", () => {
    afterEach(() => vi.useRealTimers());

    it("opens its menu where the finger is and chooses it, once", async () => {
      vi.useFakeTimers();
      const { pushed } = mount(markup({ chosen: false }), replies);

      $("hit").dispatchEvent(touch("pointerdown", 395, 150));
      vi.advanceTimersByTime(499);
      expect(named(pushed, "graph_ctx_menu")).toEqual([]);
      vi.advanceTimersByTime(1);
      await vi.runAllTimersAsync();

      expect(named(pushed, "select")).toEqual([["select", { type: "edge", id: "p1" }]]);
      expect(named(pushed, "graph_ctx_menu")).toHaveLength(1);
      expect(menu().hidden).toBe(false);

      $("hit").dispatchEvent(touch("pointerup", 395, 150));
      $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
      $("hit").dispatchEvent(
        new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 395, clientY: 150 }),
      );
      await vi.runAllTimersAsync();
      expect(menu().hidden).toBe(false);
      expect(named(pushed, "graph_ctx_menu")).toHaveLength(1);
    });

    it("a finger that moves or lifts first opens nothing", async () => {
      vi.useFakeTimers();
      const { pushed } = mount(markup(), replies);

      $("hit").dispatchEvent(touch("pointerdown", 395, 150));
      window.dispatchEvent(touch("pointermove", 395, 180));
      vi.advanceTimersByTime(600);
      $("hit").dispatchEvent(touch("pointerdown", 395, 150));
      window.dispatchEvent(touch("pointerup", 395, 150));
      vi.advanceTimersByTime(600);
      await vi.runAllTimersAsync();

      expect(named(pushed, "graph_ctx_menu")).toEqual([]);
    });
  });
});

describe("the ringed ends", () => {
  it("follow the line while a card is dragged, and go back when the move is refused", async () => {
    const { pushed } = mount(markup(), { graph_place: () => ({ ok: false }) });

    $("grip").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 40, 30));
    window.dispatchEvent(pointer("pointermove", 70, 40));

    expect($("dot-from").getAttribute("cx")).toBe("430");
    expect($("dot-from").getAttribute("cy")).toBe("130");
    expect($("dot-to").getAttribute("cx")).toBe("430");

    window.dispatchEvent(pointer("pointerup", 70, 40));
    await settle();
    await settle();

    expect(named(pushed, "graph_place")).toHaveLength(1);
    expect($("dot-from").getAttribute("cx")).toBe("370");
    expect($("dot-from").getAttribute("cy")).toBe("100");
  });
});

describe("a port", () => {
  it("a press anywhere in its area, off the dot, starts a line rather than a pan", async () => {
    const { hook, pushed } = mount(markup(), { graph_connect_start: () => ({ targets: ["done"] }) });

    $("port").dispatchEvent(pointer("pointerdown", 378, 70));
    await settle();

    expect(named(pushed, "graph_connect_start")).toEqual([["graph_connect_start", { from: "work" }]]);
    expect(hook.pan).toBeFalsy();
  });
});

describe("a fixed Layers row", () => {
  it("dragged, it is not carried and the canvas says why in the kind's words", async () => {
    const { pushed } = mount(markup(), {
      tree_fixed: () => ({ note: "The trigger stays at the start." }),
    });

    $("row-trigger").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 10, 30));
    await settle();

    expect(named(pushed, "tree_fixed")).toEqual([["tree_fixed", { id: "trigger" }]]);
    expect(document.querySelector("[data-graph-note]").textContent).toBe(
      "The trigger stays at the start.",
    );
    expect($("row-trigger").dataset.treeLifted).toBeUndefined();

    window.dispatchEvent(pointer("pointerup", 10, 30));
    expect(named(pushed, "tree_drop")).toEqual([]);
  });

  it("with no words from the kind, the builder's sentence", async () => {
    mount(markup(), { tree_fixed: () => ({ note: null }) });

    $("row-trigger").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 10, 30));
    await settle();

    expect(document.querySelector("[data-graph-note]").textContent).toBe(
      "This step stays where it is.",
    );
  });
});

describe("Delete on several chosen groups", () => {
  const del = () =>
    window.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Delete", bubbles: true, cancelable: true }),
    );

  it("asks in the canvas's own window, never the browser's, and Remove removes them", () => {
    const confirm = window.confirm;
    window.confirm = () => {
      throw new Error("the browser's confirm was asked");
    };
    const { hook, pushed } = mount(markup());
    hook.chosen = new Set(["work", "done"]);

    del();

    expect($("ask").hidden).toBe(false);
    expect($("ask").textContent).toContain("Remove these 2 groups? Undo brings them back.");
    expect(document.activeElement.dataset.graphAsk).toBe("keep");
    expect(named(pushed, "graph_remove_many")).toEqual([]);

    $("ask").querySelector("[data-graph-ask='remove']").click();
    expect(named(pushed, "graph_remove_many")).toEqual([
      ["graph_remove_many", { ids: ["work", "done"] }],
    ]);
    expect($("ask").hidden).toBe(true);
    window.confirm = confirm;
  });

  it("is a window like any other while it asks: no key reaches the canvas behind it", () => {
    const { hook, pushed } = mount(markup());
    hook.chosen = new Set(["work", "done"]);
    const duplicate = () =>
      window.dispatchEvent(new KeyboardEvent("keydown", { key: "d", code: "KeyD", metaKey: true }));

    del();
    expect(document.querySelector("[data-pb-modal]")).toBe($("ask"));
    duplicate();
    expect(named(pushed, "graph_duplicate")).toEqual([]);

    $("ask").querySelector("[data-graph-ask='keep']").click();
    duplicate();
    expect(named(pushed, "graph_duplicate")).toEqual([
      ["graph_duplicate", { ids: ["work", "done"] }],
    ]);
  });

  it("Escape or Keep leaves them all", () => {
    const { hook, pushed } = mount(markup());
    hook.chosen = new Set(["work", "done"]);

    del();
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    expect($("ask").hidden).toBe(true);

    del();
    $("ask").querySelector("[data-graph-ask='keep']").click();

    expect($("ask").hidden).toBe(true);
    expect(named(pushed, "graph_remove_many")).toEqual([]);
    expect(hook.chosen.size).toBe(2);
  });
});

describe("a line's menu, made plain", () => {
  const kinds = [
    { kind: "title", label: "From Work to Done" },
    { kind: "heading", label: "Pipe kind" },
    { key: "pipe_kind:always", label: "Make it always", choice: true, checked: false },
    {
      key: "pipe_kind:success",
      label: "Make it the success path",
      colour: "#15803d",
      choice: true,
      checked: true,
    },
    {
      key: "pipe_kind:failure",
      label: "Make it the failure path",
      colour: "#dc2626",
      choice: true,
      checked: false,
    },
    { kind: "separator" },
    { key: "condition", label: "Edit settings" },
    { kind: "separator" },
    { key: "remove", label: "Remove", tone: "danger" },
  ];
  const replies = { graph_ctx_menu: () => ({ items: kinds }) };
  const item = (key) => menu().querySelector(`[data-graph-menu-item='${key}']`);
  const right = (el) =>
    el.dispatchEvent(
      new MouseEvent("contextmenu", { bubbles: true, cancelable: true, clientX: 395, clientY: 150 }),
    );

  it("a right press on a line not chosen chooses it, so the Inspector shows the line it changes", async () => {
    const { pushed } = mount(markup({ chosen: false }), replies);

    right($("hit"));
    await settle();

    expect(named(pushed, "select")).toEqual([["select", { type: "edge", id: "p1" }]]);
    expect(menu().hidden).toBe(false);
  });

  it("names the line it is for, and its kinds are radio items with the line's own checked and focused", async () => {
    mount(markup(), replies);

    right($("hit"));
    await settle();

    expect(menu().querySelector("[data-graph-menu-title]").textContent).toBe("From Work to Done");
    expect(menu().getAttribute("aria-label")).toBe("From Work to Done");

    const roles = ["pipe_kind:always", "pipe_kind:success", "pipe_kind:failure"].map((key) => [
      item(key).getAttribute("role"),
      item(key).getAttribute("aria-checked"),
    ]);
    expect(roles).toEqual([
      ["menuitemradio", "false"],
      ["menuitemradio", "true"],
      ["menuitemradio", "false"],
    ]);
    expect(item("remove").getAttribute("role")).toBe("menuitem");
    expect(item("remove").hasAttribute("aria-checked")).toBe(false);
    expect(document.activeElement).toBe(item("pipe_kind:success"));
  });

  it("a kind item carries its colour as a bar, and Remove is not drawn in the failure red at rest", async () => {
    mount(markup(), replies);

    right($("hit"));
    await settle();

    const bar = item("pipe_kind:failure").querySelector("[data-graph-menu-bar]");
    expect(bar.style.backgroundColor).not.toBe("");
    expect(item("pipe_kind:always").querySelector("[data-graph-menu-bar]")).toBeNull();

    const rest = item("remove").className.split(" ").filter((name) => !name.includes(":"));
    expect(rest.some((name) => name.includes("danger"))).toBe(false);
    expect(item("remove").className).toContain("hover:text-(--pb-danger-5)");
  });

  it("opens beside the group the line comes out of, not over it", async () => {
    const { hook } = mount(markup(), replies);
    $("work").getBoundingClientRect = () => ({
      left: 300,
      top: 100,
      right: 480,
      bottom: 240,
      width: 180,
      height: 140,
    });
    menu().getBoundingClientRect = () => ({ width: 200, height: 160 });

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 400, clientY: 300 }));
    await settle();

    const [left, top] = [parseFloat(menu().style.left), parseFloat(menu().style.top)];
    const over = left < 480 && left + 200 > 300 && top < 240 && top + 160 > 100;
    expect(over).toBe(false);
    expect([left, top]).toEqual([400, 300]);

    hook.closeMenu();
    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 250, clientY: 200 }));
    await settle();

    expect([menu().style.left, menu().style.top]).toEqual(["50px", "200px"]);
  });

  it("Edit settings chooses the line and opens the left panel's drawer, where the Inspector is", async () => {
    const el = markup();
    const body = document.createElement("div");
    body.id = "pb-kind-body";
    document.body.append(body);
    const { pushed } = mount(el, replies);

    right($("hit"));
    await settle();
    item("condition").click();

    expect(body.getAttribute("data-open-library")).toBe("true");
    expect(named(pushed, "select")).toEqual([
      ["select", { type: "edge", id: "p1" }],
      ["select", { type: "edge", id: "p1" }],
    ]);
  });

  it("on a canvas only watched, a press on a line says why no menu opens", async () => {
    const watched = markup();
    watched.dataset.editable = "false";
    watched.dataset.noteWatching = "Another tab is editing.";
    const { pushed } = mount(watched, replies);

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toEqual([]);
    expect(document.querySelector("[data-graph-note]").textContent).toBe("Another tab is editing.");
  });
});

describe("the focus after a line's menu", () => {
  const replies = {
    graph_ctx_menu: () => ({
      items: [{ key: "pipe_kind:failure", label: "Make it the failure path", choice: true }],
    }),
  };
  const tab = () => {
    const event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true });
    (document.activeElement || document.body).dispatchEvent(event);
    return event.defaultPrevented;
  };

  it("a pick from the badge's menu gives the focus back to the badge, and Tab adds nothing", async () => {
    const { pushed } = mount(markup(), replies);

    $("badge").click();
    await settle();
    document.activeElement.click();

    expect(named(pushed, "ctx")).toHaveLength(1);
    expect(document.activeElement).toBe($("badge"));
    expect(tab()).toBe(false);
    expect(document.querySelector("[data-graph-quick]").hidden).toBe(true);
  });

  it("a pick from the menu of a line pressed gives the focus to the line's stop in its card", async () => {
    mount(markup(), replies);

    $("hit").dispatchEvent(new MouseEvent("click", { bubbles: true, clientX: 395, clientY: 150 }));
    await settle();
    document.activeElement.click();

    expect(document.activeElement).toBe($("stop"));
    expect(tab()).toBe(false);
    expect(document.querySelector("[data-graph-quick]").hidden).toBe(true);
  });

  it("Escape on the badge's menu gives the focus back to the badge", async () => {
    mount(markup(), replies);

    $("badge").click();
    await settle();
    document.activeElement.dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }),
    );

    expect(menu().hidden).toBe(true);
    expect(document.activeElement).toBe($("badge"));
  });

  it("Enter typed again before the menu's items come neither reopens it nor asks twice", async () => {
    let answer;
    const slow = { graph_ctx_menu: () => new Promise((resolve) => (answer = resolve)) };
    const { pushed } = mount(markup(), slow);
    const enter = () => {
      const event = new KeyboardEvent("keydown", { key: "Enter", bubbles: true, cancelable: true });
      document.activeElement.dispatchEvent(event);
      return event.defaultPrevented;
    };

    $("stop").focus();
    enter();
    expect(enter()).toBe(true);
    expect(enter()).toBe(true);
    answer(replies.graph_ctx_menu());
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toHaveLength(1);
    expect(menu().hidden).toBe(false);
    expect(document.activeElement.dataset.graphMenuItem).toBe("pipe_kind:failure");
  });

  it("on a canvas only watched, a press on the badge says why no menu opens, as its line does", async () => {
    const watched = markup();
    watched.dataset.editable = "false";
    watched.dataset.noteWatching = "Another tab is editing.";
    const { pushed } = mount(watched, replies);

    $("badge").click();
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toEqual([]);
    expect(menu().hidden).toBe(true);
    expect(document.querySelector("[data-graph-note]").textContent).toBe("Another tab is editing.");
  });
});

describe("a menu item with choices", () => {
  const groups = (count) =>
    Array.from({ length: count }, (_, at) => ({ id: `g${at}`, label: at === 0 ? "Ask first" : `Group ${at}` }));
  const replies = (choices) => ({
    graph_ctx_menu: () => ({
      items: [
        { key: "pipe_kind:failure", label: "Make it the failure path" },
        { key: "loop", label: "Make it a loop", choices },
      ],
    }),
  });
  const key = (name) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true });
    document.activeElement.dispatchEvent(event);
    return event;
  };
  const item = (name) => document.querySelector(`[data-graph-menu-item="${name}"]`);
  const sub = () => document.querySelector("[data-graph-submenu]");
  const open = async (choices) => {
    const mounted = mount(markup(), replies(choices));
    $("badge").click();
    await settle();
    return mounted;
  };

  it("with several, reads as an item with a submenu, opens it on a press, and a pick runs it with that choice", async () => {
    const { pushed } = await open(groups(3));

    expect(item("loop").getAttribute("role")).toBe("menuitem");
    expect(item("loop").getAttribute("aria-haspopup")).toBe("menu");
    expect(item("loop").getAttribute("aria-expanded")).toBe("false");
    expect(item("loop").textContent).toContain("›");

    item("loop").click();
    expect(item("loop").getAttribute("aria-expanded")).toBe("true");
    expect(sub().getAttribute("role")).toBe("menu");
    const choices = [...sub().querySelectorAll("[data-graph-submenu-item]")];
    expect(choices.map((choice) => choice.textContent)).toEqual(["Ask first", "Group 1", "Group 2"]);
    expect(choices.every((choice) => choice.getAttribute("role") === "menuitem")).toBe(true);
    expect(document.activeElement).toBe(choices[0]);
    expect(sub().querySelector("input")).toBeNull();

    key("ArrowDown");
    expect(document.activeElement).toBe(choices[1]);
    key("End");
    expect(document.activeElement).toBe(choices[2]);
    document.activeElement.click();

    expect(named(pushed, "ctx")).toEqual([
      ["ctx", expect.objectContaining({ action: "loop", type: "edge", id: "p1", choice: "g2" })],
    ]);
    expect(menu().hidden).toBe(true);
    expect(document.activeElement).toBe($("badge"));
  });

  it("Right opens the submenu, Left and Escape close it and give the focus back to the item", async () => {
    const { pushed } = await open(groups(3));

    key("ArrowDown");
    expect(document.activeElement).toBe(item("loop"));
    key("ArrowRight");
    expect(document.activeElement.dataset.graphSubmenuItem).toBe("g0");

    key("ArrowLeft");
    expect(sub()).toBeNull();
    expect(document.activeElement).toBe(item("loop"));
    expect(item("loop").getAttribute("aria-expanded")).toBe("false");

    key("ArrowRight");
    key("Escape");
    expect(sub()).toBeNull();
    expect(menu().hidden).toBe(false);
    expect(document.activeElement).toBe(item("loop"));
    expect(named(pushed, "ctx")).toEqual([]);
  });

  it("past eight choices has a search field that keeps the ones it matches", async () => {
    await open(groups(12));

    item("loop").click();
    const field = sub().querySelector("[data-graph-submenu-search]");
    expect(document.activeElement).toBe(field);

    field.value = "group 1";
    field.dispatchEvent(new Event("input"));
    const shown = [...sub().querySelectorAll("[data-graph-submenu-item]:not([hidden])")];
    expect(shown.map((choice) => choice.dataset.graphSubmenuItem)).toEqual(["g1", "g10", "g11"]);

    key("ArrowDown");
    expect(document.activeElement.dataset.graphSubmenuItem).toBe("g1");
    key("ArrowUp");
    expect(document.activeElement.dataset.graphSubmenuItem).toBe("g11");
  });

  it("with one choice runs at once with it, and with none as a plain item", async () => {
    const one = await open(groups(1));
    expect(item("loop").getAttribute("aria-haspopup")).toBeNull();
    item("loop").click();
    expect(sub()).toBeNull();
    expect(named(one.pushed, "ctx")).toEqual([["ctx", expect.objectContaining({ action: "loop", choice: "g0" })]]);

    for (const hook of live.splice(0)) hook.destroyed();
    const none = await open([]);
    item("loop").click();
    expect(named(none.pushed, "ctx")).toHaveLength(1);
    expect(named(none.pushed, "ctx")[0][1]).not.toHaveProperty("choice");
  });
});

describe("a menu item whose choices are colour dots", () => {
  const colours = [
    { id: "plain", label: "Grey", colour: "var(--pb-text-muted-3)" },
    { id: "ok", label: "Green", colour: "var(--pb-success-solid)" },
    { id: "no", label: "Red", colour: "var(--pb-danger-solid-2)" },
    { id: "blue", label: "Blue", colour: "var(--pb-focus-cool-solid)" },
  ];
  const replies = {
    graph_ctx_menu: () => ({
      items: [
        { key: "pipe_colour", label: "Colour", as: "dots", choices: colours, picked: "ok" },
        { key: "pipe_kind:condition", label: "Make it a condition", choice: true, checked: true },
        { key: "remove", label: "Remove" },
      ],
      check: [["path", { d: "M5 12l5 5 9-9" }]],
    }),
  };
  const key = (name) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true });
    document.activeElement.dispatchEvent(event);
    return event;
  };
  const dot = (id) => document.querySelector(`[data-graph-menu-dot="${id}"]`);

  it("draws one named dot per choice in its colour, the picked one checked with a mark", async () => {
    mount(markup(), replies);
    $("badge").click();
    await settle();

    const row = document.querySelector("[data-graph-menu-dots=pipe_colour]");
    expect(row.getAttribute("role")).toBe("group");
    expect(document.getElementById(row.getAttribute("aria-labelledby")).textContent).toBe("Colour");
    const dots = [...row.querySelectorAll("[data-graph-menu-dot]")];
    expect(dots.map((one) => one.getAttribute("aria-label"))).toEqual(["Grey", "Green", "Red", "Blue"]);
    expect(dots.map((one) => one.title)).toEqual(["Grey", "Green", "Red", "Blue"]);
    expect(dots.every((one) => one.getAttribute("role") === "menuitemradio")).toBe(true);
    expect(dots.filter((one) => one.getAttribute("aria-checked") === "true")).toEqual([dot("ok")]);
    expect(dot("ok").querySelector("svg")).not.toBeNull();
    expect(dot("no").querySelector("svg")).toBeNull();
    expect(dot("blue").style.backgroundColor).toBe("var(--pb-focus-cool-solid)");
    expect(document.activeElement.dataset.graphMenuItem).toBe("pipe_kind:condition");
  });

  it("Up reaches the row once at its picked dot, Left and Right go along it, Enter runs it with that choice", async () => {
    const { pushed } = mount(markup(), replies);
    $("badge").click();
    await settle();

    key("ArrowUp");
    expect(document.activeElement).toBe(dot("ok"));
    key("ArrowRight");
    expect(document.activeElement).toBe(dot("no"));
    key("ArrowLeft");
    key("ArrowLeft");
    expect(document.activeElement).toBe(dot("plain"));
    key("ArrowLeft");
    expect(document.activeElement).toBe(dot("blue"));
    key("ArrowDown");
    expect(document.activeElement.dataset.graphMenuItem).toBe("pipe_kind:condition");
    key("ArrowUp");
    key("ArrowRight");
    document.activeElement.click();

    expect(named(pushed, "ctx")).toEqual([
      ["ctx", expect.objectContaining({ action: "pipe_colour", type: "edge", id: "p1", choice: "no" })],
    ]);
    expect(menu().hidden).toBe(true);
    expect(document.activeElement).toBe($("badge"));
  });

  it("on a canvas only watched, nothing opens", async () => {
    const watched = markup();
    watched.dataset.editable = "false";
    const { pushed } = mount(watched, replies);

    $("badge").click();
    await settle();

    expect(named(pushed, "graph_ctx_menu")).toEqual([]);
    expect(document.querySelector("[data-graph-menu-dot]")).toBeNull();
  });
});

describe("a line named and coloured from its menu", () => {
  const replies = (picked = { name: "", colour: null, dots: "ok" }) => ({
    graph_ctx_menu: () => ({
      items: [
        {
          key: "pipe_name",
          label: "Name this path",
          as: "field",
          picked: picked.name,
          placeholder: "Success, Reject…",
          choices: [
            { id: "success", label: "Success", colour: "var(--pb-success-solid)" },
            { id: "reject", label: "Reject", colour: "var(--pb-danger-solid-2)" },
            { id: "otherwise", label: "Otherwise", colour: null },
          ],
        },
        {
          key: "pipe_colour",
          label: "Colour",
          as: "dots",
          picked: picked.dots,
          choices: [
            { id: "plain", label: "Grey", colour: "var(--pb-text-muted-3)" },
            { id: "ok", label: "Green", colour: "var(--pb-success-solid)" },
            ...(picked.colour
              ? [{ id: picked.colour, label: picked.colour, colour: picked.colour, ink: "#000000" }]
              : []),
          ],
        },
        { key: "pipe_custom", label: "Custom colour…", as: "colour", picked: picked.colour },
        { key: "remove", label: "Remove" },
      ],
      check: [["path", { d: "M5 12l5 5 9-9" }]],
    }),
  });
  const key = (name) => {
    const event = new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true });
    document.activeElement.dispatchEvent(event);
    return event;
  };
  const field = () => document.querySelector("[data-graph-menu-field=pipe_name]");
  const typeIn = (input, text) => {
    input.value = text;
    input.dispatchEvent(new Event("input", { bubbles: true }));
  };

  it("on a line just drawn the focus starts in the name field, and Enter runs the item with the words", async () => {
    const { pushed, handlers } = mount(markup(), replies());
    handlers["pb:graph-line-menu"]({ id: "p1", fresh: true });
    await settle();

    expect(document.activeElement).toBe(field());
    expect(field().getAttribute("aria-label")).toBe("Name this path");
    expect(field().placeholder).toBe("Success, Reject…");

    typeIn(field(), "  Paid  ");
    expect(key("Home").defaultPrevented).toBe(false);
    expect(key("ArrowLeft").defaultPrevented).toBe(false);
    expect(key(" ").defaultPrevented).toBe(false);
    expect(document.activeElement).toBe(field());
    key("Enter");

    expect(named(pushed, "ctx")).toEqual([
      ["ctx", expect.objectContaining({ action: "pipe_name", type: "edge", id: "p1", name: "Paid" })],
    ]);
    expect(menu().hidden).toBe(true);
  });

  it("a line's menu opened again starts on its first item, its field holding its name", async () => {
    const { handlers } = mount(markup(), replies({ name: "Paid", colour: null, dots: "ok" }));
    handlers["pb:graph-line-menu"]({ id: "p1" });
    await settle();

    expect(field().value).toBe("Paid");
    expect(document.activeElement).toBe(field());
    key("ArrowDown");
    expect(document.activeElement.dataset.graphMenuChip).toBe("success");
    key("ArrowRight");
    expect(document.activeElement.dataset.graphMenuChip).toBe("reject");
    key("ArrowDown");
    expect(document.activeElement.dataset.graphMenuDot).toBe("ok");
  });

  it("a chip runs the item with its own words; empty words run nothing; Escape closes", async () => {
    const { pushed, handlers } = mount(markup(), replies());
    handlers["pb:graph-line-menu"]({ id: "p1", fresh: true });
    await settle();

    typeIn(field(), "   ");
    key("Enter");
    expect(named(pushed, "ctx")).toEqual([]);
    expect(field().getAttribute("aria-invalid")).toBe("true");

    const chips = [...document.querySelectorAll("[data-graph-menu-chip]")];
    expect(chips.map((chip) => chip.textContent)).toEqual(["Success", "Reject", "Otherwise"]);
    expect(chips.every((chip) => chip.getAttribute("role") === "menuitem")).toBe(true);
    chips[1].click();
    expect(named(pushed, "ctx")).toEqual([
      ["ctx", expect.objectContaining({ action: "pipe_name", id: "p1", name: "Reject" })],
    ]);

    handlers["pb:graph-line-menu"]({ id: "p1", fresh: true });
    await settle();
    key("Escape");
    expect(menu().hidden).toBe(true);
    expect(named(pushed, "ctx")).toHaveLength(1);
  });

  it("Custom colour turns into a colour field and a hex field; a pick or a hex value runs it with that colour", async () => {
    const { pushed } = mount(markup(), replies());
    $("badge").click();
    await settle();

    document.querySelector("[data-graph-menu-item=pipe_custom]").click();
    await settle();
    const wheel = document.querySelector("input[type=color][data-graph-menu-colour]");
    const hex = document.querySelector("[data-graph-menu-hex]");
    expect(document.activeElement).toBe(hex);
    expect(wheel.getAttribute("aria-label")).toBe("Custom colour…");

    hex.value = "nope";
    hex.dispatchEvent(new Event("input", { bubbles: true }));
    key("Enter");
    expect(named(pushed, "ctx")).toEqual([]);
    expect(hex.getAttribute("aria-invalid")).toBe("true");

    hex.value = "E5A50A";
    hex.dispatchEvent(new Event("input", { bubbles: true }));
    expect(wheel.value).toBe("#e5a50a");
    key("Enter");
    expect(named(pushed, "ctx")).toEqual([
      ["ctx", expect.objectContaining({ action: "pipe_custom", id: "p1", colour: "#e5a50a" })],
    ]);

    $("badge").click();
    await settle();
    document.querySelector("[data-graph-menu-item=pipe_custom]").click();
    const again = document.querySelector("input[type=color][data-graph-menu-colour]");
    again.value = "#336699";
    again.dispatchEvent(new Event("change", { bubbles: true }));
    expect(named(pushed, "ctx").at(-1)).toEqual([
      "ctx",
      expect.objectContaining({ action: "pipe_custom", colour: "#336699" }),
    ]);
  });

  it("a line of a colour of its own shows it as one more dot, checked, its mark in the ink that reads on it", async () => {
    mount(markup(), replies({ name: "", colour: "#f5d90a", dots: "#f5d90a" }));
    $("badge").click();
    await settle();

    const own = document.querySelector('[data-graph-menu-dot="#f5d90a"]');
    expect(own.getAttribute("aria-checked")).toBe("true");
    expect(own.getAttribute("aria-label")).toBe("#f5d90a");
    expect(own.style.backgroundColor).toBe("rgb(245, 217, 10)");
    expect(own.style.color).toBe("rgb(0, 0, 0)");
    expect(own.querySelector("svg")).not.toBeNull();
    const swatch = document.querySelector("[data-graph-menu-item=pipe_custom] span");
    expect(swatch.style.background).toContain("rgb(245, 217, 10)");
  });
});

describe("the canvas opening in a view laid out late", () => {
  it("opens on its cards again on each resize until the person presses anywhere", () => {
    const { hook } = mount(markup());
    const open = vi.spyOn(hook, "open");

    hook.resized();
    hook.resized();
    expect(open).toHaveBeenCalledTimes(2);

    document.body.dispatchEvent(pointer("pointerdown", 10, 10));
    hook.resized();
    expect(open).toHaveBeenCalledTimes(2);
  });

  it("stops opening again once the wheel scrolls it or a fit is asked", () => {
    const wheeled = mount(markup());
    const open = vi.spyOn(wheeled.hook, "open");
    $("viewport").dispatchEvent(new WheelEvent("wheel", { bubbles: true, deltaY: 40 }));
    wheeled.hook.resized();
    expect(open).not.toHaveBeenCalled();

    for (const hook of live.splice(0)) hook.destroyed();
    const fitted = mount(markup());
    const again = vi.spyOn(fitted.hook, "open");
    fitted.handlers["pb:graph-fit"]({});
    fitted.hook.resized();
    expect(again).not.toHaveBeenCalled();
  });
});

describe("the words of a line's menu", () => {
  const note = "Success and failure paths need a step before this line that can succeed or fail.";
  const replies = {
    graph_ctx_menu: () => ({
      items: [
        { key: "pipe_kind:failure", label: "Make it the failure path" },
        { key: "paths_note", label: note, icon: "info", disabled: true },
      ],
    }),
  };

  it("every item carries its words as its title, and a note that cannot be pressed wraps them", async () => {
    mount(markup(), replies);

    $("badge").click();
    await settle();

    const item = menu().querySelector("[data-graph-menu-item='pipe_kind:failure']");
    const row = menu().querySelector("[data-graph-menu-item='paths_note']");
    const words = (button) => button.querySelector("span:not([data-graph-menu-bar]):last-child");

    expect(item.title).toBe("Make it the failure path");
    expect(words(item).classList.contains("truncate")).toBe(true);
    expect(row.title).toBe(note);
    expect(row.disabled).toBe(true);
    expect(words(row).textContent).toBe(note);
    expect(words(row).classList.contains("truncate")).toBe(false);
    expect(words(row).classList.contains("whitespace-normal")).toBe(true);
  });
});
