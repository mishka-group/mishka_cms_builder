// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it } from "vitest";
import hooks from "../js/index.js";
import { bendLeg, bendPoints, nearestPort, revealScroll } from "../js/pb_graph.js";

// Decide over Publish, a chosen pipe between them turning on a level bar at y 230, its ringed ends,
// its bend handle and the ports of both cards, as `GraphCanvas` draws a graph that flows down.
function markup() {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true" data-sides="left right top bottom" data-port-y="22">
      <p data-graph-note role="status" aria-live="polite"></p>
      <div data-graph-quick hidden></div>
      <div data-graph-menu role="menu" hidden></div>
      <div data-graph-ask hidden></div>
      <div id="viewport" data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div id="stage" data-graph-stage data-zoom="100" data-w="1200" data-h="800">
          <svg>
            <path id="pipe" data-edge="p1" data-from="decide" data-to="publish"
              data-points="331,180 331,230 131,230 131,300" data-from-side="bottom"
              data-to-side="top" d="M331 180 V230 H131 V300"></path>
            <path id="hit" data-edge-hit="p1" d="M331 180 V230 H131 V300"></path>
          </svg>
          <button id="badge" type="button" data-label-for="p1" data-chosen style="left:231px;top:230px">If approved</button>
          <section id="decide" data-card data-id="decide" data-end="decide" data-x="200" data-y="40"
            style="width:262px;height:140px">
            <button id="decide-grip" data-grip>Decide</button>
            <span id="decide-left" data-port="left" data-port-of="decide" role="button"><span data-port-dot></span></span>
            <span id="decide-bottom" data-port="bottom" data-port-of="decide" role="button"><span data-port-dot></span></span>
            <span id="decide-right" data-port="right" data-port-of="decide" role="button"><span data-port-dot></span></span>
          </section>
          <section id="publish" data-card data-id="publish" data-end="publish" data-x="0" data-y="300"
            style="width:262px;height:140px">
            <button data-grip>Publish</button>
            <span id="publish-top" data-port="top" data-port-of="publish" role="button"><span data-port-dot></span></span>
            <span id="publish-right" data-port="right" data-port-of="publish" role="button"><span data-port-dot></span></span>
          </section>
          <svg id="ends">
            <circle id="dot-from" data-edge-dot="p1" data-dot-end="from" cx="331" cy="180"></circle>
            <circle id="dot-to" data-edge-dot="p1" data-dot-end="to" cx="131" cy="300"></circle>
            <rect id="bend" data-edge-bend="p1" data-axis="y" x="222" y="226" width="18" height="8"></rect>
          </svg>
        </div>
      </div>
    </div>
    <ul data-graph-tree data-editable="true" role="tree">
      <li id="row-a" data-tree-row="a" data-tree-type="node" data-tree-label="Fetch" tabindex="0">
        <button type="button" data-tree-pick>Fetch</button>
      </li>
    </ul>
    <header>
      <span id="pb-kind-inspector-name" data-rename-id="approve" data-rename-type="node"
        data-rename-label="Approve the post">Approve the post</span>
      <input id="address" type="text" />
    </header>`;

  document.getElementById("stage").getBoundingClientRect = () => ({ left: 0, top: 0 });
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

const $ = (id) => document.getElementById(id);
const settle = () => new Promise((resolve) => setTimeout(resolve, 0));
const named = (pushed, name) => pushed.filter(([event]) => event === name);
const pointer = (type, x, y, extra = {}) =>
  new PointerEvent(type, { bubbles: true, button: 0, clientX: x, clientY: y, ...extra });

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  document.body.innerHTML = "";
});

describe("a pipe's bend", () => {
  it("dragged, moves the bar it turns on as the pointer goes and pushes how far once", () => {
    const { pushed } = mount(markup());

    $("bend").dispatchEvent(pointer("pointerdown", 231, 230));
    window.dispatchEvent(pointer("pointermove", 231, 250));
    window.dispatchEvent(pointer("pointermove", 233, 262));

    expect($("pipe").getAttribute("d")).toBe("M331 180 V262 H131 V300");
    expect($("bend").getAttribute("y")).toBe("258");

    window.dispatchEvent(pointer("pointerup", 233, 262));

    expect(named(pushed, "graph_route")).toEqual([["graph_route", { id: "p1", bend: 32 }]]);
    expect(named(pushed, "graph_place")).toEqual([]);
  });

  it("Escape puts the bar back and pushes nothing", () => {
    const { pushed } = mount(markup());

    $("bend").dispatchEvent(pointer("pointerdown", 231, 230));
    window.dispatchEvent(pointer("pointermove", 231, 280));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    window.dispatchEvent(pointer("pointerup", 231, 280));

    expect($("pipe").getAttribute("d")).toBe("M331 180 V230 H131 V300");
    expect(named(pushed, "graph_route")).toEqual([]);
  });
});

describe("a pipe's end, carried with a plain drag", () => {
  it("let go on another port of the same card, pins that side; the port under the pointer is lit", () => {
    const { pushed } = mount(markup());

    $("dot-from").dispatchEvent(pointer("pointerdown", 331, 180));
    window.dispatchEvent(pointer("pointermove", 300, 120));
    window.dispatchEvent(pointer("pointermove", 205, 64));

    expect($("decide-left").dataset.lit).toBe("true");
    expect($("decide-bottom").dataset.lit).toBeUndefined();

    window.dispatchEvent(pointer("pointerup", 205, 64));

    expect(named(pushed, "graph_route")).toEqual([
      ["graph_route", { id: "p1", end: "from", side: "left" }],
    ]);
    expect(named(pushed, "graph_reconnect")).toEqual([]);
    expect(named(pushed, "graph_connect_start")).toEqual([]);
    expect($("decide-left").dataset.lit).toBeUndefined();
  });

  it("let go on another card's port, moves the end there with that side", () => {
    const { pushed } = mount(markup());

    $("dot-to").dispatchEvent(pointer("pointerdown", 131, 300));
    window.dispatchEvent(pointer("pointermove", 300, 70));
    window.dispatchEvent(pointer("pointermove", 458, 64));
    window.dispatchEvent(pointer("pointerup", 458, 64));

    expect(named(pushed, "graph_reconnect")).toEqual([
      ["graph_reconnect", { id: "p1", end: "to", to: "decide", side: "right" }],
    ]);
  });

  const starts = async (chosen, drawn) => {
    const el = markup();
    if (!chosen) delete $("badge").dataset.chosen;
    const { hook, pushed } = mount(el, { graph_connect_start: () => ({ targets: ["publish"] }) });
    if (drawn) hook.lineMenuAt("p1", undefined, drawn === "fresh");

    $("dot-from").dispatchEvent(pointer("pointerdown", 331, 180));
    window.dispatchEvent(pointer("pointermove", 131, 320));
    await settle();
    window.dispatchEvent(pointer("pointerup", 131, 320));
    return pushed;
  };

  it("from the dot a line starts at, draws a new line while that one is not chosen", async () => {
    const pushed = await starts(false);

    expect(named(pushed, "graph_connect")).toEqual([
      ["graph_connect", { from: "decide", to: "publish" }],
    ]);
    expect(named(pushed, "graph_reconnect")).toEqual([]);
    expect($("pipe").style.opacity).toBe("");
  });

  it("from the dot of the line just drawn, draws a new line too, though it is the chosen one", async () => {
    const pushed = await starts(true, "fresh");

    expect(named(pushed, "graph_connect")).toHaveLength(1);
    expect(named(pushed, "graph_reconnect")).toEqual([]);
  });

  it("from the dot of a line the person chose, carries its end", async () => {
    const pushed = await starts(true, "pressed");

    expect(named(pushed, "graph_connect")).toEqual([]);
    expect(named(pushed, "graph_reconnect")).toHaveLength(1);
  });

  it("at the end a line enters, carries it whether it is chosen or not", () => {
    const el = markup();
    delete $("badge").dataset.chosen;
    const { pushed } = mount(el);

    $("dot-to").dispatchEvent(pointer("pointerdown", 131, 300));
    window.dispatchEvent(pointer("pointermove", 458, 64));
    window.dispatchEvent(pointer("pointerup", 458, 64));

    expect(named(pushed, "graph_reconnect")).toHaveLength(1);
  });

  it("with Shift held, a press on the ring starts a new line from the port instead", async () => {
    const { pushed } = mount(markup(), { graph_connect_start: () => ({ targets: ["publish"] }) });

    $("decide-bottom").dispatchEvent(pointer("pointerdown", 331, 180, { shiftKey: true }));
    await settle();

    expect(named(pushed, "graph_connect_start")).toEqual([
      ["graph_connect_start", { from: "decide" }],
    ]);
  });
});

// The canvas's drop pill words, as `GraphCanvas` puts them on it.
function sayings(el) {
  Object.assign(el.dataset, {
    sayConnect: "Connect to {name}",
    sayRefused: "Can't connect here: {reason}",
    sayRefusedWhy: "it does not take this line",
  });
  $("publish").dataset.label = "Publish";
  return el;
}

const pill = () => document.querySelector("[data-graph-pill]");

describe("the drop pill of a line drawn from a port", () => {
  it("says which card it joins and rings the port it lands on", async () => {
    mount(sayings(markup()), { graph_connect_start: () => ({ targets: ["publish"] }) });

    $("decide-bottom").dispatchEvent(pointer("pointerdown", 331, 180, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 131, 320));
    await settle();

    expect(pill().textContent).toBe("Connect to Publish");
    expect(pill().dataset.tone).toBe("ok");
    expect($("publish-top").dataset.lit).toBe("true");

    window.dispatchEvent(pointer("pointerup", 131, 320));
    expect(pill()).toBe(null);
    expect($("publish-top").dataset.lit).toBeUndefined();
  });

  it("says why a card refuses it, in the kind's words or the canvas's own", async () => {
    mount(sayings(markup()), {
      graph_connect_start: () => ({ targets: [], refused: { publish: "Publish takes no line." } }),
    });

    $("decide-bottom").dispatchEvent(pointer("pointerdown", 331, 180, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 131, 360));
    await settle();

    expect(pill().textContent).toBe("Can't connect here: Publish takes no line.");
    expect(pill().dataset.tone).toBe("no");
    expect($("publish-top").dataset.lit).toBeUndefined();

    window.dispatchEvent(pointer("pointermove", 300, 100));
    expect(pill().textContent).toBe("Can't connect here: it does not take this line");

    window.dispatchEvent(pointer("pointermove", 900, 700));
    expect(pill()).toBe(null);
  });
});

describe("a group's grip", () => {
  it("drags the group even where a side port's press area lies over it", async () => {
    const { pushed } = mount(markup());
    $("decide-grip").getBoundingClientRect = () => ({ left: 200, top: 40, right: 462, bottom: 84 });
    $("decide-left").querySelector("[data-port-dot]").getBoundingClientRect = () => ({
      left: 194,
      top: 56,
      width: 12,
      height: 12,
    });

    $("decide-left").dispatchEvent(pointer("pointerdown", 211, 62));
    window.dispatchEvent(pointer("pointermove", 251, 92));
    window.dispatchEvent(pointer("pointerup", 251, 92));
    await settle();

    expect(named(pushed, "graph_connect_start")).toEqual([]);
    expect(named(pushed, "graph_place")).toEqual([["graph_place", { id: "decide", x: 240, y: 70 }]]);
  });

  it("drags the group by its frame, off its rows", async () => {
    const { pushed } = mount(markup());

    $("publish").dispatchEvent(pointer("pointerdown", 2, 200));
    window.dispatchEvent(pointer("pointermove", 42, 210));
    window.dispatchEvent(pointer("pointerup", 42, 210));
    await settle();

    expect(named(pushed, "graph_place")).toEqual([["graph_place", { id: "publish", x: 40, y: 310 }]]);
  });
});

describe("Rename from the Inspector", () => {
  it("opens the name field at once with the focus in it, so typing goes there and Enter renames", () => {
    const { pushed } = mount(markup());
    $("address").focus();

    $("pb-kind-inspector-name").dispatchEvent(
      new CustomEvent("pb:graph-rename", { bubbles: true }),
    );
    const field = document.querySelector("[data-tree-rename]");

    expect(document.activeElement).toBe(field);
    expect(field.value).toBe("Approve the post");

    field.value = "If approved";
    field.dispatchEvent(new KeyboardEvent("keydown", { key: "Enter", bubbles: true }));

    expect($("address").value).toBe("");
    expect(named(pushed, "tree_rename")).toEqual([
      ["tree_rename", { type: "node", id: "approve", value: "If approved" }],
    ]);
    expect(document.querySelector("[data-tree-rename]")).toBeNull();
  });
});

describe("a page that only watches", () => {
  const watched = () => {
    const el = markup();
    el.dataset.editable = "false";
    el.dataset.noteWatching = "Another tab is editing.";
    const note = document.createElement("p");
    note.dataset.graphNote = "";
    el.prepend(note);
    const mounted = mount(el);
    $("row-a").closest("[data-graph-tree]").dataset.editable = "false";
    return { ...mounted, note };
  };

  const press = (el, init) =>
    el.dispatchEvent(new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...init }));

  it.each([
    ["Rename from the Inspector", () =>
      $("pb-kind-inspector-name").dispatchEvent(
        new CustomEvent("pb:graph-rename", { bubbles: true }),
      )],
    ["F2 on a row of Layers", () => press($("row-a"), { key: "F2" })],
    ["Delete on a row of Layers", () => press($("row-a"), { key: "Delete" })],
  ])("says so on %s and changes nothing", (_name, act) => {
    const { pushed, note } = watched();
    act();

    expect(note.textContent).toBe("Another tab is editing.");
    expect(note.dataset.shown).toBe("true");
    expect(document.querySelector("[data-tree-rename]")).toBeNull();
    expect(pushed).toEqual([]);
  });
});

describe("Escape in Layers", () => {
  it("chooses nothing and lets go of the row's focus, so no ring stays", () => {
    const { pushed } = mount(markup());
    $("row-a").focus();

    $("row-a").dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));

    expect(named(pushed, "select")).toEqual([["select", {}]]);
    expect(document.activeElement).toBe(document.body);
  });

  it("lets go of the focus a press left on the row's own button too", () => {
    mount(markup());
    const pick = $("row-a").querySelector("[data-tree-pick]");
    pick.focus();

    pick.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));

    expect(document.activeElement).toBe(document.body);
  });
});

describe("the geometry of a set route", () => {
  it("a bend moves the middle leg across itself, the legs either side stretching", () => {
    const points = [
      [0, 0],
      [0, 50],
      [200, 50],
      [200, 100],
    ];
    expect(bendLeg(points)).toBe(1);
    expect(bendPoints(points, 1, "y", 20)).toEqual([
      [0, 0],
      [0, 70],
      [200, 70],
      [200, 100],
    ]);
    expect(bendLeg([[0, 0], [10, 0]])).toBeNull();
  });

  it("the nearest port of a card to a point", () => {
    const box = { x: 0, y: 0, w: 200, h: 100 };
    expect(nearestPort({ box, at: { x: 100, y: 96 }, sides: ["left", "bottom"] })).toMatchObject({
      side: "bottom",
      point: [100, 100],
    });
  });

  it("a card is brought into view with the least scroll, and not moved when it shows", () => {
    const base = { zoom: 1, air: [0, 0], vw: 500, vh: 400, pad: 20 };
    expect(revealScroll({ ...base, box: { x: 100, y: 100, w: 200, h: 100 }, scroll: [0, 0] })).toEqual([0, 0]);
    expect(revealScroll({ ...base, box: { x: 600, y: 100, w: 200, h: 100 }, scroll: [0, 0] })).toEqual([320, 0]);
    expect(revealScroll({ ...base, box: { x: 50, y: 100, w: 200, h: 100 }, scroll: [300, 0] })).toEqual([30, 0]);
  });
});
