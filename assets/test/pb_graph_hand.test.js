// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";
import {
  cardAt,
  connectPath,
  dropIndex,
  edgeSpeed,
  nearestCard,
  portPoint,
  sideFacing,
  snapTo,
  wheelZoom,
  zoomAbout,
  zoomIn,
} from "../js/pb_graph.js";

// The graph canvas as `GraphCanvas` draws it: two cards, "work" and "done", one line between
// them, a zoom label, and a stage larger than its viewport so it can scroll.
function markup(zoom = 100) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div id="viewport" data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div id="stage" data-graph-stage data-zoom="${zoom}" data-w="1200" data-h="800"
          data-min="60" data-max="130" data-step="10"
          style="--pb-graph-zoom:${zoom / 100}; width:1200px; height:800px">
          <svg id="svg">
            <path id="pipe" data-edge="p1" data-from="work" data-to="done"
              data-points="370,100 400,100 400,300 430,300" data-from-side="right"
              data-to-side="left" d="M370 100 H400 V300 H430"></path>
          </svg>
          <section id="work" data-card data-id="work" data-end="work" data-x="100" data-y="40"
            style="left:100px; top:40px; width:262px; height:120px">
            <button id="grip" data-grip>Work</button>
          </section>
          <section id="done" data-card data-id="done" data-end="done" data-x="430" data-y="260"
            style="left:430px; top:260px; width:262px; height:120px">
            <button data-grip>Done</button>
          </section>
        </div>
      </div>
      <span id="pb-graph-zoom-label">${zoom}%</span>
    </div>`;
  return document.getElementById("pb-graph");
}

function mount(el, answer = () => ({ ok: true })) {
  const pushed = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = el;
  hook.pushEvent = (event, payload) => {
    pushed.push([event, payload]);
    return Promise.resolve().then(() => answer(event, payload));
  };
  hook.handleEvent = () => {};
  hook.mounted();
  live.push(hook);
  return { hook, pushed };
}

// Every hook a test mounted, taken off the page after it as LiveView would.
const live = [];

const pointer = (type, x, y, extra = {}) =>
  new PointerEvent(type, {
    bubbles: true,
    button: 0,
    pointerId: 1,
    clientX: x,
    clientY: y,
    ...extra,
  });

const $ = (id) => document.getElementById(id);

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  vi.useRealTimers();
  document.body.innerHTML = "";
});

describe("zoom arithmetic", () => {
  it("keeps the stage point under the pointer when the zoom changes", () => {
    // The pointer 100 px into the viewport, scrolled 200 px: stage point 300 at zoom 1.
    const scroll = zoomAbout({ scroll: 200, offset: 100, from: 1, to: 1.2 });
    expect(scroll).toBe(260);
    expect((scroll + 100) / 1.2).toBeCloseTo(300);
  });

  it("is a whole percent inside the range, and a wheel turns it smoothly", () => {
    expect(zoomIn({ percent: 141.6, min: 60, max: 130 })).toBe(130);
    expect(zoomIn({ percent: 87.4, min: 60, max: 130 })).toBe(87);
    expect(wheelZoom({ percent: 100, deltaY: -100 })).toBeGreaterThan(100);
    expect(wheelZoom({ percent: 100, deltaY: 100 })).toBeLessThan(100);
  });
});

describe("PbGraph pans by the bare stage", () => {
  it("scrolls the viewport with the pointer, chooses nothing and pushes nothing", () => {
    const { hook, pushed } = mount(markup());
    const viewport = $("viewport");
    viewport.scrollLeft = 100;
    viewport.scrollTop = 50;

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 260, 170));
    window.dispatchEvent(pointer("pointerup", 260, 170));

    expect(viewport.scrollLeft).toBe(140);
    expect(viewport.scrollTop).toBe(80);
    expect(pushed).toEqual([]);
    expect(hook.swallowClick).toBe(true);
    expect($("work").style.transform).toBe("");
  });

  it("leaves a press on the stage that did not travel to the click that clears the choice", () => {
    const { hook } = mount(markup());

    $("svg").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointerup", 301, 200));

    expect(hook.swallowClick).toBeFalsy();
    expect($("viewport").scrollLeft).toBe(0);
  });

  it("pans from the air around the stage, which clears the choice only after a still press", () => {
    const el = markup();
    const air = document.createElement("div");
    air.dataset.graphAir = "";
    $("viewport").insertBefore(air, $("stage"));
    air.appendChild($("stage"));
    const { pushed } = mount(el);
    let clicks = 0;
    air.addEventListener("click", () => clicks++);
    const click = () =>
      air.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true }));
    const from = $("viewport").scrollLeft;

    air.dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 260, 170));
    window.dispatchEvent(pointer("pointerup", 260, 170));
    click();

    expect($("viewport").scrollLeft).toBe(from + 40);
    expect(clicks).toBe(0);

    air.dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointerup", 300, 200));
    click();

    expect(clicks).toBe(1);
    expect(pushed).toEqual([]);
  });

  it("does not pan from a card, which the card's own drag takes", () => {
    mount(markup());
    $("viewport").scrollLeft = 100;

    $("grip").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 200, 200));

    expect($("viewport").scrollLeft).toBe(100);
    expect($("work").style.transform).toBe("translate(-100px)");
  });

  it("pans for a viewer who may not edit too", () => {
    const el = markup();
    el.dataset.editable = "false";
    mount(el);

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 250, 200));

    expect($("viewport").scrollLeft).toBe(50);
  });
});

describe("PbGraph zooms about the pointer", () => {
  it("zooms with Ctrl and the wheel at once, keeps the point under the pointer, and tells the server once it rests", () => {
    vi.useFakeTimers();
    const { pushed } = mount(markup());
    const viewport = $("viewport");
    viewport.scrollLeft = 200;

    for (let i = 0; i < 3; i++) {
      const wheel = new WheelEvent("wheel", {
        bubbles: true,
        cancelable: true,
        ctrlKey: true,
        deltaY: -40,
        clientX: 100,
        clientY: 0,
      });
      $("stage").dispatchEvent(wheel);
      expect(wheel.defaultPrevented).toBe(true);
    }

    const zoom = Number($("stage").dataset.zoom);
    expect(zoom).toBeGreaterThan(100);
    expect($("stage").style.getPropertyValue("--pb-graph-zoom")).toBe(String(zoom / 100));
    expect($("pb-graph-zoom-label").textContent).toBe(`${zoom}%`);
    expect((viewport.scrollLeft + 100) / (zoom / 100)).toBeCloseTo(300, 0);
    expect(pushed).toEqual([]);

    vi.advanceTimersByTime(200);
    expect(pushed).toEqual([["graph_zoom", { zoom }]]);
  });

  it("leaves a plain wheel to scroll the page, and stays inside the kind's range", () => {
    mount(markup(125));

    const plain = new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: -400 });
    $("stage").dispatchEvent(plain);
    expect(plain.defaultPrevented).toBe(false);
    expect($("stage").dataset.zoom).toBe("125");

    $("stage").dispatchEvent(
      new WheelEvent("wheel", { bubbles: true, cancelable: true, metaKey: true, deltaY: -800 }),
    );
    expect($("stage").dataset.zoom).toBe("130");
  });

  it("keeps the zoom it set over a patch drawn before the server heard of it", () => {
    vi.useFakeTimers();
    const { hook } = mount(markup());

    $("stage").dispatchEvent(
      new WheelEvent("wheel", { bubbles: true, cancelable: true, ctrlKey: true, deltaY: -100 }),
    );
    const zoom = $("stage").dataset.zoom;

    $("stage").dataset.zoom = "100";
    $("stage").style.setProperty("--pb-graph-zoom", "1");
    hook.updated();

    expect($("stage").dataset.zoom).toBe(zoom);
  });

  it("zooms with two fingers about the middle of them", () => {
    mount(markup());
    const touch = { pointerType: "touch" };

    $("stage").dispatchEvent(pointer("pointerdown", 100, 100, { ...touch, pointerId: 1 }));
    $("stage").dispatchEvent(pointer("pointerdown", 200, 100, { ...touch, pointerId: 2 }));
    window.dispatchEvent(pointer("pointermove", 220, 100, { ...touch, pointerId: 2 }));

    expect($("stage").dataset.zoom).toBe("120");

    window.dispatchEvent(pointer("pointerup", 220, 100, { ...touch, pointerId: 2 }));
    window.dispatchEvent(pointer("pointerup", 100, 100, { ...touch, pointerId: 1 }));
    expect($("stage").dataset.zoom).toBe("120");
  });
});

describe("edgeSpeed", () => {
  it("is nothing in the middle, faster nearer an edge, negative at the start", () => {
    expect(edgeSpeed({ at: 300, from: 0, to: 600 })).toBe(0);
    expect(edgeSpeed({ at: 590, from: 0, to: 600 })).toBeGreaterThan(
      edgeSpeed({ at: 570, from: 0, to: 600 }),
    );
    expect(edgeSpeed({ at: 700, from: 0, to: 600 })).toBe(18);
    expect(edgeSpeed({ at: 5, from: 0, to: 600 })).toBeLessThan(0);
  });
});

// The stage's box on the screen follows the viewport's scroll, as a browser's does.
function scrolling() {
  const viewport = $("viewport");
  const stage = $("stage");
  stage.getBoundingClientRect = () => ({ left: -viewport.scrollLeft, top: -viewport.scrollTop });
  viewport.getBoundingClientRect = () => ({ left: 0, top: 0, right: 600, bottom: 400 });
  return viewport;
}

describe("PbGraph's drag counts the scroll and the zoom", () => {
  it("keeps the card under the pointer when the viewport scrolls in the middle of a drag", async () => {
    const { pushed } = mount(markup());
    const viewport = scrolling();

    $("grip").dispatchEvent(pointer("pointerdown", 110, 50));
    window.dispatchEvent(pointer("pointermove", 210, 50));
    expect($("work").style.transform).toBe("translate(100px)");

    viewport.scrollLeft = 300;
    viewport.dispatchEvent(new Event("scroll"));
    expect($("work").style.transform).toBe("translate(400px)");

    window.dispatchEvent(pointer("pointerup", 210, 50));
    expect(pushed.filter(([event]) => event === "graph_place")).toEqual([
      ["graph_place", { id: "work", x: 500, y: 40 }],
    ]);
  });

  it("keeps it under the pointer when the zoom changes in the middle of a drag", () => {
    const { hook } = mount(markup());
    scrolling();

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 130, 0));
    hook.zoomTo(65, 0, 0);

    expect($("work").style.transform).toBe("translate(200px)");
  });

  it("scrolls the viewport near its edge while the pointer stays there, and grows the stage", () => {
    vi.useFakeTimers({ toFake: ["requestAnimationFrame", "cancelAnimationFrame"] });
    mount(markup());
    const viewport = scrolling();

    $("grip").dispatchEvent(pointer("pointerdown", 200, 100));
    window.dispatchEvent(pointer("pointermove", 598, 100));
    const before = Number.parseInt($("work").style.transform.match(/-?\d+/)[0], 10);

    for (let i = 0; i < 60; i++) vi.advanceTimersToNextFrame();

    expect(viewport.scrollLeft).toBeGreaterThan(0);
    const after = Number.parseInt($("work").style.transform.match(/-?\d+/)[0], 10);
    expect(after).toBe(before + viewport.scrollLeft);
    expect(Number.parseInt($("stage").style.width, 10)).toBe(100 + after + 262 + 160);
    expect($("svg").getAttribute("width")).toBe($("stage").style.width.replace("px", ""));
  });

  it("stops scrolling when the pointer leaves the edge, and puts the stage back on Escape", () => {
    vi.useFakeTimers({ toFake: ["requestAnimationFrame", "cancelAnimationFrame"] });
    mount(markup());
    const viewport = scrolling();

    $("grip").dispatchEvent(pointer("pointerdown", 200, 100));
    window.dispatchEvent(pointer("pointermove", 598, 100));
    vi.advanceTimersToNextFrame();
    window.dispatchEvent(pointer("pointermove", 300, 100));
    vi.advanceTimersToNextFrame();
    const at = viewport.scrollLeft;
    vi.advanceTimersToNextFrame();
    expect(viewport.scrollLeft).toBe(at);

    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    expect($("stage").style.width).toBe("1200px");
  });

  it("is never smaller than the viewport, so all of it can be dropped on", () => {
    markup(50);
    Object.defineProperty($("viewport"), "clientWidth", { value: 1400 });
    Object.defineProperty($("viewport"), "clientHeight", { value: 900 });
    mount(document.getElementById("pb-graph"));

    expect($("stage").style.minWidth).toBe("2800px");
    expect($("stage").style.minHeight).toBe("1800px");
  });
});

describe("snapTo", () => {
  const box = { x: 100, y: 44, w: 262, h: 120 };
  const other = { x: 430, y: 40, w: 262, h: 120 };

  it("lands an edge within reach on another card's, and draws a guide across both", () => {
    const { dx, dy, guides } = snapTo({ box, others: [other], near: 6 });
    expect(dy).toBe(-4);
    expect(dx).toBe(0);
    expect(guides).toEqual([{ axis: "y", at: 40, from: 100, to: 692 }]);
  });

  it("takes the nearest of edges and centres, and nothing out of reach", () => {
    const centred = { x: 430 + 131 - 131 + 3, y: 400, w: 262, h: 60 };
    expect(snapTo({ box: centred, others: [other], near: 6 }).dx).toBe(-3);
    expect(snapTo({ box: { ...box, y: 60 }, others: [other], near: 6 })).toEqual({
      dx: 0,
      dy: 0,
      guides: [],
    });
  });

  it("snaps an axis with no guide to the grid, and is off at 0", () => {
    expect(snapTo({ box: { ...box, x: 107, y: 300 }, others: [], near: 6, grid: 18 })).toEqual({
      dx: 1,
      dy: 6,
      guides: [],
    });
    expect(snapTo({ box, others: [other], near: 0 }).dy).toBe(0);
  });
});

describe("PbGraph snaps a dragged card to guides", () => {
  it("shows a guide when a top comes within reach, and lands both tops level", () => {
    const el = markup();
    el.dataset.snapGuides = "6";
    const { pushed } = mount(el);

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 20, 223));

    expect($("work").style.transform).toBe("translate(20px, 220px)");
    expect(document.querySelectorAll("[data-graph-guide]").length).toBeGreaterThan(0);

    window.dispatchEvent(pointer("pointerup", 20, 223));
    expect(pushed.filter(([event]) => event === "graph_place")).toEqual([
      ["graph_place", { id: "work", x: 120, y: 260 }],
    ]);
  });

  it("draws the guide in the focus token", () => {
    const el = markup();
    el.dataset.snapGuides = "6";
    mount(el);

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 20, 223));

    expect(document.querySelector("[data-graph-guide]").style.background).toContain("var(--pb-focus");
    window.dispatchEvent(pointer("pointerup", 20, 223));
  });

  it("moves freely with Alt held, and draws no guide", () => {
    const el = markup();
    el.dataset.snapGuides = "6";
    mount(el);

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 20, 223, { altKey: true }));

    expect($("work").style.transform).toBe("translate(20px, 223px)");
    expect(document.querySelectorAll("[data-graph-guide]").length).toBe(0);
  });

  it("clears its guides when the drag ends", async () => {
    const el = markup();
    el.dataset.snapGuides = "6";
    mount(el);

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 20, 223));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));

    expect(document.querySelectorAll("[data-graph-guide]").length).toBe(0);
  });
});

describe("PbGraph keeps an edge's wide line on its drawn one", () => {
  it("moves the line a press chooses the edge by with the drawn line, and puts it back", () => {
    markup();
    const hit = document.createElementNS("http://www.w3.org/2000/svg", "path");
    hit.id = "hit";
    hit.dataset.edgeHit = "p1";
    hit.setAttribute("d", $("pipe").getAttribute("d"));
    $("svg").appendChild(hit);
    mount(document.getElementById("pb-graph"));

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 50, 30));
    expect($("hit").getAttribute("d")).toBe($("pipe").getAttribute("d"));
    expect($("hit").getAttribute("d")).not.toBe("M370 100 H400 V300 H430");

    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    expect($("hit").getAttribute("d")).toBe("M370 100 H400 V300 H430");
  });

  it("does not pan from an edge's wide line, which chooses the edge", () => {
    markup();
    const hit = document.createElementNS("http://www.w3.org/2000/svg", "path");
    hit.id = "hit";
    hit.dataset.edgeHit = "p1";
    $("svg").appendChild(hit);
    const { hook } = mount(document.getElementById("pb-graph"));

    $("hit").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 200, 200));

    expect(hook.pan).toBeFalsy();
    expect($("viewport").scrollLeft).toBe(0);
  });
});

const settled = () => new Promise((resolve) => setTimeout(resolve, 0));

describe("connect geometry", () => {
  const box = { x: 100, y: 40, w: 262, h: 120 };

  it("puts a side port on the header line and a top or bottom one at the middle", () => {
    expect(portPoint(box, "right", 22)).toEqual([362, 62]);
    expect(portPoint(box, "left")).toEqual([100, 100]);
    expect(portPoint(box, "top")).toEqual([231, 40]);
    expect(portPoint(box, "bottom")).toEqual([231, 160]);
  });

  it("ends a line on the side that faces where it comes from", () => {
    expect(sideFacing(box, [0, 100]).side).toBe("left");
    expect(sideFacing(box, [900, 90]).side).toBe("right");
    expect(sideFacing(box, [231, 600]).point).toEqual([231, 160]);
  });

  it("draws the line straight out of its port, then one bend", () => {
    const points = connectPath([362, 62], "right", [430, 300]);
    expect(points[0]).toEqual([362, 62]);
    expect(points[1][1]).toBe(62);
    expect(points.at(-1)).toEqual([430, 300]);
  });

  it("snaps to the nearest card it may join within reach, and finds the card under a point", () => {
    const boxes = { a: box, b: { x: 430, y: 260, w: 262, h: 120 } };
    expect(nearestCard({ at: { x: 420, y: 300 }, boxes, ids: new Set(["b"]), near: 24 })).toBe("b");
    expect(nearestCard({ at: { x: 420, y: 300 }, boxes, ids: new Set(["a"]), near: 24 })).toBe(
      null,
    );
    expect(cardAt({ at: { x: 150, y: 50 }, boxes })).toBe("a");
    expect(cardAt({ at: { x: 50, y: 50 }, boxes })).toBe(null);
  });
});

// The markup with a port on the right of "work", as `GraphCanvas` draws one.
function withPort() {
  const el = markup();
  const port = document.createElement("span");
  port.id = "port";
  port.dataset.port = "right";
  port.dataset.portOf = "work";
  port.dataset.portY = "22";
  $("work").appendChild(port);
  return el;
}

const connects = (pushed) => pushed.filter(([event]) => event.startsWith("graph_connect"));

describe("PbGraph drags a line out of a port", () => {
  it("asks which cards the kind takes, lights them, snaps to one, and connects on release", async () => {
    const { pushed } = mount(withPort(), (event) =>
      event === "graph_connect_start" ? { targets: ["done"] } : { ok: true },
    );

    $("port").dispatchEvent(pointer("pointerdown", 362, 62));
    expect(connects(pushed)).toEqual([["graph_connect_start", { from: "work" }]]);
    await settled();
    expect($("done").dataset.connect).toBe("target");

    window.dispatchEvent(pointer("pointermove", 200, 400));
    const line = document.querySelector("[data-connect-line]");
    expect(line.getAttribute("d").startsWith("M362 62")).toBe(true);
    expect(line.getAttribute("d")).toBe("M362 62 H281 V400 H200");

    window.dispatchEvent(pointer("pointermove", 415, 300));
    expect($("done").dataset.connectOver).toBe("true");
    expect(line.getAttribute("d").endsWith("H561")).toBe(true);

    window.dispatchEvent(pointer("pointerup", 415, 300));
    expect(connects(pushed).at(-1)).toEqual(["graph_connect", { from: "work", to: "done" }]);
    expect(document.querySelector("[data-connect-line]")).toBe(null);
    expect($("done").dataset.connect).toBe(undefined);
    expect($("done").dataset.connectOver).toBe(undefined);
  });

  it("pushes the card under the pointer even when it is not lit, so the kind says why not", async () => {
    const { pushed } = mount(withPort(), (event) =>
      event === "graph_connect_start" ? { targets: [] } : { ok: false },
    );

    $("port").dispatchEvent(pointer("pointerdown", 362, 62));
    await settled();
    expect($("done").dataset.connect).toBe("dull");

    window.dispatchEvent(pointer("pointermove", 150, 60));
    window.dispatchEvent(pointer("pointerup", 150, 60));
    expect(connects(pushed).at(-1)).toEqual(["graph_connect", { from: "work", to: "work" }]);
  });

  it("makes nothing when let go on the bare stage, or on Escape", async () => {
    const { pushed } = mount(withPort(), () => ({ targets: ["done"] }));

    $("port").dispatchEvent(pointer("pointerdown", 362, 62));
    window.dispatchEvent(pointer("pointermove", 900, 700));
    window.dispatchEvent(pointer("pointerup", 900, 700));

    $("port").dispatchEvent(pointer("pointerdown", 362, 62));
    window.dispatchEvent(pointer("pointermove", 415, 300));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    window.dispatchEvent(pointer("pointerup", 415, 300));
    await settled();

    expect(connects(pushed).filter(([event]) => event === "graph_connect")).toEqual([]);
    expect(document.querySelector("[data-connect-line]")).toBe(null);
  });

  it("works with a finger, and not for a viewer who may not edit", () => {
    const el = withPort();
    el.dataset.editable = "false";
    const { pushed } = mount(el);

    $("port").dispatchEvent(pointer("pointerdown", 362, 62, { pointerType: "touch" }));
    expect(connects(pushed)).toEqual([]);

    el.dataset.editable = "true";
    $("port").dispatchEvent(pointer("pointerdown", 362, 62, { pointerType: "touch" }));
    expect(connects(pushed)).toEqual([["graph_connect_start", { from: "work" }]]);
  });
});

// The markup of a kind whose edges join nodes: the cards are no ends, each one's node is, with
// the stage box it was drawn at, and the port sits on the node.
function withNodePort() {
  const el = markup();
  for (const id of ["work", "done"]) delete $(id).dataset.end;
  const nodes = [
    ["fetch", "work", 110, 80],
    ["mail", "done", 440, 300],
  ];
  for (const [id, card, x, y] of nodes) {
    const node = document.createElement("button");
    node.id = id;
    Object.assign(node.dataset, { end: id, x: `${x}`, y: `${y}`, endW: "242", endH: "40" });
    $(card).appendChild(node);
  }
  const port = document.createElement("span");
  port.id = "port";
  Object.assign(port.dataset, { port: "right", portOf: "fetch", portY: "20" });
  $("work").appendChild(port);
  return el;
}

describe("PbGraph drags a line between nodes, for a kind whose edges join nodes", () => {
  it("starts at the node's port, lights the nodes, and joins the node it is let go on", async () => {
    const { pushed } = mount(withNodePort(), (event) =>
      event === "graph_connect_start" ? { targets: ["mail"] } : { ok: true },
    );

    $("port").dispatchEvent(pointer("pointerdown", 352, 100));
    expect(connects(pushed)).toEqual([["graph_connect_start", { from: "fetch" }]]);
    await settled();
    expect($("mail").dataset.connect).toBe("target");
    expect($("done").dataset.connect).toBe(undefined);

    window.dispatchEvent(pointer("pointermove", 500, 320));
    const line = document.querySelector("[data-connect-line]");
    expect(line.getAttribute("d").startsWith("M352 100")).toBe(true);
    expect($("mail").dataset.connectOver).toBe("true");

    window.dispatchEvent(pointer("pointerup", 500, 320));
    expect(connects(pushed).at(-1)).toEqual(["graph_connect", { from: "fetch", to: "mail" }]);
  });
});

// The markup with p1 chosen, a handle on each of its ends, as `GraphCanvas` draws them.
function withHandles() {
  const el = markup();
  for (const [end, [x, y]] of [
    ["from", [370, 100]],
    ["to", [430, 300]],
  ]) {
    const handle = document.createElementNS("http://www.w3.org/2000/svg", "circle");
    handle.id = `end-${end}`;
    handle.dataset.edgeEnd = end;
    handle.dataset.edgeOf = "p1";
    handle.setAttribute("cx", x);
    handle.setAttribute("cy", y);
    $("svg").appendChild(handle);
  }
  return el;
}

describe("PbGraph carries an arrow's end to another card", () => {
  it("draws the arrow from its other end to the pointer and pushes graph_reconnect on a card", () => {
    const { pushed } = mount(withHandles());

    $("end-from").dispatchEvent(pointer("pointerdown", 370, 100));
    expect($("pipe").style.opacity).toBe("0.25");
    window.dispatchEvent(pointer("pointermove", 500, 320));
    expect(
      document.querySelector("[data-connect-line]").getAttribute("d").startsWith("M430 300"),
    ).toBe(true);

    window.dispatchEvent(pointer("pointerup", 500, 320));
    expect(pushed).toEqual([["graph_reconnect", { id: "p1", end: "from", to: "done" }]]);
    expect($("pipe").style.opacity).toBe("");
    expect(document.querySelector("[data-connect-line]")).toBe(null);
  });

  it("takes a press on a port that lies over a chosen arrow's end as a press on that end", () => {
    const el = withHandles();
    const port = document.createElement("span");
    port.id = "port-under";
    Object.assign(port.dataset, { port: "left", portOf: "done" });
    $("done").appendChild(port);
    const { pushed } = mount(el);

    $("port-under").dispatchEvent(pointer("pointerdown", 434, 296));
    expect($("pipe").style.opacity).toBe("0.25");
    expect(connects(pushed)).toEqual([]);

    window.dispatchEvent(pointer("pointermove", 150, 60));
    window.dispatchEvent(pointer("pointerup", 150, 60));
    expect(pushed).toEqual([["graph_reconnect", { id: "p1", end: "to", to: "work" }]]);
  });

  it("leaves the arrow as it was when let go on the bare stage or on the card it ends at", () => {
    const { pushed } = mount(withHandles());

    $("end-to").dispatchEvent(pointer("pointerdown", 430, 300));
    window.dispatchEvent(pointer("pointermove", 900, 700));
    window.dispatchEvent(pointer("pointerup", 900, 700));

    $("end-to").dispatchEvent(pointer("pointerdown", 430, 300));
    window.dispatchEvent(pointer("pointermove", 500, 320));
    window.dispatchEvent(pointer("pointerup", 500, 320));

    expect(pushed).toEqual([]);
    expect($("pipe").style.opacity).toBe("");
  });
});

describe("dropIndex", () => {
  it("is the place before the first row whose middle is below the point", () => {
    expect(dropIndex([320, 370], 300)).toBe(0);
    expect(dropIndex([320, 370], 345)).toBe(1);
    expect(dropIndex([320, 370], 900)).toBe(2);
    expect(dropIndex([], 10)).toBe(0);
  });
});

// The markup with a node "lone" in "work", two nodes in "done" (rows at stage y 300–340 and
// 350–390), and a library entry outside the canvas, each with its box on the screen.
function withPieces() {
  const el = markup();
  const node = (id, top, parent) => {
    const button = document.createElement("button");
    button.id = id;
    button.dataset.graphNode = id;
    button.getBoundingClientRect = () => ({
      left: 440,
      right: 680,
      top,
      bottom: top + 40,
      width: 240,
      height: 40,
    });
    $(parent).appendChild(button);
  };
  node("lone", 90, "work");
  node("first", 300, "done");
  node("second", 350, "done");

  const body = document.createElement("div");
  body.id = "pb-kind-body";
  body.dataset.openLibrary = "true";
  body.innerHTML = `<button id="tile" data-graph-entry="steps:log" draggable="true">Log</button>`;
  document.body.appendChild(body);
  return el;
}

const moves = (pushed) =>
  pushed.filter(([event]) => event === "graph_move" || event === "graph_drop");

describe("PbGraph carries a node or an entry to an exact place", () => {
  it("carries a node between two nodes of another container, a line showing where", () => {
    const { pushed } = mount(withPieces());

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 480, 200));
    expect(document.querySelector("[data-graph-ghost]")).not.toBe(null);

    window.dispatchEvent(pointer("pointermove", 500, 345));
    expect($("done").dataset.dropTarget).toBe("true");
    expect(document.querySelector("[data-graph-insert]").dataset.graphInsert).toBe("1");

    window.dispatchEvent(pointer("pointerup", 500, 345));
    expect(moves(pushed)).toEqual([["graph_move", { id: "lone", container: "done", index: 1 }]]);
    expect(document.querySelector("[data-graph-ghost]")).toBe(null);
    expect(document.querySelector("[data-graph-insert]")).toBe(null);
    expect($("done").dataset.dropTarget).toBe(undefined);
  });

  it("draws the line that shows where a node lands in the focus token", () => {
    mount(withPieces());

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 480, 200));
    window.dispatchEvent(pointer("pointermove", 500, 345));

    const line = document.querySelector("[data-graph-insert]");
    expect(line.style.background).toContain("var(--pb-focus");
    window.dispatchEvent(pointer("pointerup", 500, 345));
  });

  it("carries a library entry out of its drawer onto a container, first of its nodes", () => {
    const { pushed } = mount(withPieces());

    $("tile").dispatchEvent(pointer("pointerdown", 20, 20));
    window.dispatchEvent(pointer("pointermove", 60, 40));
    expect($("pb-kind-body").dataset.openLibrary).toBe(undefined);

    window.dispatchEvent(pointer("pointermove", 500, 290, { pointerType: "touch" }));
    window.dispatchEvent(pointer("pointerup", 500, 290, { pointerType: "touch" }));
    expect(moves(pushed)).toEqual([
      ["graph_drop", { entry: "steps:log", container: "done", index: 0 }],
    ]);
  });

  it("counts the room kept for a container inside another, so a drop under it lands under it", () => {
    const el = withPieces();
    $("second").remove();
    const slot = document.createElement("div");
    slot.dataset.graphSlot = "inner";
    slot.getBoundingClientRect = () => ({ left: 440, right: 680, top: 345, bottom: 365 });
    $("done").appendChild(slot);
    const { pushed } = mount(el);

    for (const y of [372, 350]) {
      $("tile").dispatchEvent(pointer("pointerdown", 20, 20));
      window.dispatchEvent(pointer("pointermove", 60, 40));
      window.dispatchEvent(pointer("pointermove", 500, y));
      window.dispatchEvent(pointer("pointerup", 500, y));
    }

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 480, 200));
    window.dispatchEvent(pointer("pointermove", 500, 372));
    expect(document.querySelector("[data-graph-insert]").dataset.graphInsert).toBe("2");
    window.dispatchEvent(pointer("pointerup", 500, 372));

    expect(moves(pushed)).toEqual([
      ["graph_drop", { entry: "steps:log", container: "done", index: 2 }],
      ["graph_drop", { entry: "steps:log", container: "done", index: 1 }],
      ["graph_move", { id: "lone", container: "done", index: 2 }],
    ]);
  });

  it("leaves a press that did not travel to the click, and puts nothing down on Escape", () => {
    const { pushed } = mount(withPieces());

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointerup", 451, 100));

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 500, 345));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    window.dispatchEvent(pointer("pointerup", 500, 345));

    expect(moves(pushed)).toEqual([]);
    expect(document.querySelector("[data-graph-ghost]")).toBe(null);
  });

  it("keeps the browser's own drag and drop off nodes and entries", () => {
    mount(withPieces());
    const dragstart = new Event("dragstart", { bubbles: true, cancelable: true });
    $("tile").dispatchEvent(dragstart);
    expect(dragstart.defaultPrevented).toBe(true);
  });
});

describe("PbGraph puts an entry down on the bare stage", () => {
  it("pushes graph_drop with the stage point, the stage outlined while it is over it", () => {
    const { pushed } = mount(withPieces());
    $("viewport").getBoundingClientRect = () => ({ left: 0, top: 0, right: 1200, bottom: 800 });

    $("tile").dispatchEvent(pointer("pointerdown", 20, 20));
    window.dispatchEvent(pointer("pointermove", 800, 600));
    expect($("viewport").dataset.dropStage).toBe("true");

    window.dispatchEvent(pointer("pointerup", 800, 600));
    expect(moves(pushed)).toEqual([["graph_drop", { entry: "steps:log", x: 786, y: 586 }]]);
    expect($("viewport").dataset.dropStage).toBe(undefined);
  });

  it("never puts a node down on the bare stage", () => {
    const { pushed } = mount(withPieces());

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 800, 600));
    window.dispatchEvent(pointer("pointerup", 800, 600));
    expect(moves(pushed)).toEqual([]);
  });
});

// The markup with the container "inner" inside "work".
function withInner() {
  const el = markup();
  const inner = document.createElement("section");
  inner.id = "inner";
  inner.dataset.card = "";
  inner.dataset.id = "inner";
  inner.dataset.parent = "work";
  inner.dataset.x = "110";
  inner.dataset.y = "100";
  inner.setAttribute("style", "left:110px; top:100px; width:240px; height:50px");
  inner.innerHTML = `<button id="inner-grip" data-grip>Inner</button>`;
  $("stage").appendChild(inner);
  return el;
}

const sent = (pushed, name) => pushed.filter(([event]) => event === name);

describe("PbGraph puts a container inside another, and takes it out", () => {
  it("lights a container held over for 400 ms, says so in the pill, and nests on release", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const el = markup();
    el.dataset.sayNest = "Put inside {name}";
    $("done").dataset.label = "Done";
    const { pushed } = mount(el);
    const pill = () => document.querySelector("[data-graph-pill]")?.textContent;

    $("grip").dispatchEvent(pointer("pointerdown", 110, 50));
    window.dispatchEvent(pointer("pointermove", 500, 300));
    vi.advanceTimersByTime(300);
    expect($("done").dataset.nestTarget).toBe(undefined);
    expect(pill()).toBe(undefined);
    vi.advanceTimersByTime(150);
    expect($("done").dataset.nestTarget).toBe("true");
    expect(pill()).toBe("Put inside Done");

    window.dispatchEvent(pointer("pointerup", 500, 300));
    expect(sent(pushed, "graph_nest")).toEqual([
      ["graph_nest", { id: "work", container: "done", index: 0 }],
    ]);
    expect(sent(pushed, "graph_place")).toEqual([]);
  });

  it("draws a line where the held container lands among what the other holds, and sends that index", async () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(withPieces());
    const slot = document.createElement("div");
    slot.dataset.graphSlot = "work";
    $("done").appendChild(slot);

    $("grip").dispatchEvent(pointer("pointerdown", 110, 50));
    window.dispatchEvent(pointer("pointermove", 500, 345));
    expect(document.querySelector("[data-graph-insert]")).toBe(null);
    vi.advanceTimersByTime(450);
    expect($("done").dataset.nestTarget).toBe("true");
    expect($("done").querySelector("[data-graph-insert]").dataset.graphInsert).toBe("1");

    window.dispatchEvent(pointer("pointermove", 500, 380));
    expect(document.querySelectorAll("[data-graph-insert]").length).toBe(1);
    expect($("done").querySelector("[data-graph-insert]").dataset.graphInsert).toBe("2");

    window.dispatchEvent(pointer("pointerup", 500, 380));
    expect(sent(pushed, "graph_nest")).toEqual([
      ["graph_nest", { id: "work", container: "done", index: 2 }],
    ]);
    for (let i = 0; i < 3; i++) await Promise.resolve();
    expect(document.querySelector("[data-graph-insert]")).toBe(null);
  });

  it("lights no container the server says it may not go into", async () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(markup(), (event) =>
      event === "graph_nest_targets" ? { targets: [] } : { ok: true },
    );

    $("grip").dispatchEvent(pointer("pointerdown", 110, 50));
    window.dispatchEvent(pointer("pointermove", 500, 300));
    expect(sent(pushed, "graph_nest_targets")).toEqual([["graph_nest_targets", { id: "work" }]]);
    for (let i = 0; i < 3; i++) await Promise.resolve();
    vi.advanceTimersByTime(500);
    expect($("done").dataset.nestTarget).toBe(undefined);

    window.dispatchEvent(pointer("pointerup", 500, 300));
    expect(sent(pushed, "graph_nest")).toEqual([]);
  });

  it("places as usual when it only passes over another container", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(markup());

    $("grip").dispatchEvent(pointer("pointerdown", 110, 50));
    window.dispatchEvent(pointer("pointermove", 500, 300));
    vi.advanceTimersByTime(200);
    window.dispatchEvent(pointer("pointermove", 900, 700));
    vi.advanceTimersByTime(500);
    window.dispatchEvent(pointer("pointerup", 900, 700));

    expect(sent(pushed, "graph_nest")).toEqual([]);
    expect(sent(pushed, "graph_place").length).toBe(1);
    expect($("done").dataset.nestTarget).toBe(undefined);
  });

  it("takes an inner container out onto the stage where it is let go, and back over its parent", () => {
    const el = withInner();
    el.dataset.sayOut = "Take it out onto the canvas";
    const { pushed } = mount(el);
    const pill = () => document.querySelector("[data-graph-pill]")?.textContent;

    $("inner-grip").dispatchEvent(pointer("pointerdown", 120, 110));
    window.dispatchEvent(pointer("pointermove", 150, 130));
    expect(pill()).toBe(undefined);
    window.dispatchEvent(pointer("pointerup", 150, 130));
    expect(pushed.filter(([event]) => event !== "graph_drag")).toEqual([]);
    expect($("inner").style.transform).toBe("");

    $("inner-grip").dispatchEvent(pointer("pointerdown", 120, 110));
    window.dispatchEvent(pointer("pointermove", 820, 610));
    expect(pill()).toBe("Take it out onto the canvas");
    window.dispatchEvent(pointer("pointerup", 820, 610));
    expect(pill()).toBe(undefined);
    expect(sent(pushed, "graph_nest")).toEqual([
      ["graph_nest", { id: "inner", container: "", x: 810, y: 600 }],
    ]);
  });
});

const click = (el, extra = {}) =>
  el.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, ...extra }));

describe("PbGraph chooses several containers and moves them as one", () => {
  it("adds a container to the set with Shift-click, and a plain press chooses one again", () => {
    mount(markup());
    const doneGrip = $("done").querySelector("[data-grip]");

    click($("grip"), { shiftKey: true });
    click(doneGrip, { shiftKey: true });
    expect($("work").dataset.chosen).toBe("true");
    expect($("done").dataset.chosen).toBe("true");

    click(doneGrip, { shiftKey: true });
    expect($("done").dataset.chosen).toBe(undefined);

    click($("grip"));
    expect($("work").dataset.chosen).toBe(undefined);
  });

  it("moves all of them by one of them, and places them with one push", () => {
    const { pushed } = mount(markup());
    click($("grip"), { shiftKey: true });
    click($("done").querySelector("[data-grip]"), { shiftKey: true });

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 40, 30));
    expect($("work").style.transform).toBe("translate(40px, 30px)");
    expect($("done").style.transform).toBe("translate(40px, 30px)");
    expect(sent(pushed, "graph_drag")[0][1].ids).toEqual(["work", "done"]);

    window.dispatchEvent(pointer("pointerup", 40, 30));
    expect(sent(pushed, "graph_place_many")).toEqual([
      [
        "graph_place_many",
        {
          places: [
            { id: "work", x: 140, y: 70 },
            { id: "done", x: 470, y: 290 },
          ],
        },
      ],
    ]);
    expect(sent(pushed, "graph_place")).toEqual([]);
  });

  it("chooses the containers a Shift-drag box on the bare stage touches", () => {
    mount(markup());

    $("stage").dispatchEvent(pointer("pointerdown", 50, 20, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 450, 270));
    expect(document.querySelector("[data-graph-marquee]")).not.toBe(null);
    window.dispatchEvent(pointer("pointerup", 450, 270));

    expect($("work").dataset.chosen).toBe("true");
    expect($("done").dataset.chosen).toBe("true");
    expect(document.querySelector("[data-graph-marquee]")).toBe(null);
    expect($("viewport").scrollLeft).toBe(0);
  });

  it("draws the box in the focus token", () => {
    mount(markup());

    $("stage").dispatchEvent(pointer("pointerdown", 50, 20, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 450, 270));

    const box = document.querySelector("[data-graph-marquee]");
    expect(box.style.border).toContain("var(--pb-focus");
    expect(box.style.background).toContain("var(--pb-focus");
    window.dispatchEvent(pointer("pointerup", 450, 270));
  });

  it("draws the question window in the editor's colour tokens", () => {
    const el = markup();
    el.insertAdjacentHTML(
      "afterbegin",
      '<div data-graph-ask data-keep="Keep them" data-remove="Remove" hidden></div>',
    );
    el.dataset.askRemoveMany = "Remove these {count} groups?";
    mount(el);
    click($("grip"), { shiftKey: true });
    click($("done").querySelector("[data-grip]"), { shiftKey: true });
    document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "Delete", bubbles: true }));

    const pop = el.querySelector("[data-graph-ask]");
    const drawn = Array.from(pop.querySelectorAll("*")).map((node) => node.className).join(" ");
    expect(pop.querySelector("p").className).toContain("text-(--pb-text-code)");
    expect(pop.querySelector("[data-graph-ask='keep']").className).toContain("bg-(--pb-float)");
    expect(pop.querySelector("[data-graph-ask='remove']").className).toContain("bg-(--pb-danger-5)");
    expect(drawn).not.toMatch(/#[0-9a-f]{3,6}|bg-white/i);
  });

  it("asks once in the canvas's own window, then removes all of them with Delete", () => {
    const el = markup();
    el.insertAdjacentHTML(
      "afterbegin",
      '<div data-graph-ask data-keep="Keep them" data-remove="Remove" hidden></div>',
    );
    el.dataset.askRemoveMany = "Remove these {count} groups?";
    const { pushed } = mount(el);
    const browser = vi.spyOn(window, "confirm");
    click($("grip"), { shiftKey: true });
    click($("done").querySelector("[data-grip]"), { shiftKey: true });

    const key = new KeyboardEvent("keydown", { key: "Delete", bubbles: true, cancelable: true });
    document.body.dispatchEvent(key);

    expect(browser).not.toHaveBeenCalled();
    expect(key.defaultPrevented).toBe(true);
    expect(el.querySelector("[data-graph-ask]").textContent).toContain("Remove these 2 groups?");
    expect(sent(pushed, "graph_remove_many")).toEqual([]);

    el.querySelector("[data-graph-ask='remove']").click();
    expect(sent(pushed, "graph_remove_many")).toEqual([
      ["graph_remove_many", { ids: ["work", "done"] }],
    ]);
    browser.mockRestore();
  });
});

const key = (name, extra = {}) =>
  new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true, ...extra });

describe("PbGraph chooses several steps", () => {
  it("adds a step with Shift-click or ⌘-click, takes it away with another, and marks it", () => {
    const { hook } = mount(withPieces());
    $("lone").dataset.selected = "true";

    click($("first"), { shiftKey: true });
    expect([...hook.chosen]).toEqual(["lone", "first"]);

    click($("second"), { metaKey: true });
    expect($("first").dataset.chosen).toBe("true");
    expect($("second").dataset.chosen).toBe("true");

    click($("lone"), { ctrlKey: true });
    expect($("lone").dataset.chosen).toBe(undefined);
    expect([...hook.chosen]).toEqual(["first", "second"]);

    click($("first"));
    expect(hook.chosen.size).toBe(0);
    expect($("second").dataset.chosen).toBe(undefined);
  });

  it("keeps a step chosen with a group, and marks it again after a patch", () => {
    const { hook } = mount(withPieces());

    click($("grip"), { shiftKey: true });
    click($("first"), { shiftKey: true });
    delete $("first").dataset.chosen;
    hook.updated();

    expect([...hook.chosen]).toEqual(["work", "first"]);
    expect($("work").dataset.chosen).toBe("true");
    expect($("first").dataset.chosen).toBe("true");
  });

  it("groups the steps chosen with ⌘G", () => {
    const { pushed } = mount(withPieces());
    click($("first"), { shiftKey: true });
    click($("second"), { shiftKey: true });

    document.body.dispatchEvent(key("g", { code: "KeyG", metaKey: true }));
    expect(sent(pushed, "graph_group")).toEqual([
      ["graph_group", { ids: ["first", "second"] }],
    ]);
  });

  it("takes ⌘G and ⇧⌘G right after a click, before the server marks what was pressed", () => {
    const { pushed } = mount(withPieces());
    $("done").dataset.selected = "true";

    click($("lone"));
    document.body.dispatchEvent(key("g", { code: "KeyG", metaKey: true }));
    expect(sent(pushed, "graph_group")).toEqual([["graph_group", { ids: ["lone"] }]]);

    click($("grip"));
    document.body.dispatchEvent(key("G", { code: "KeyG", metaKey: true, shiftKey: true }));
    expect(sent(pushed, "graph_ungroup")).toEqual([["graph_ungroup", { id: "work" }]]);
  });

  it("chooses the steps a Shift-drag box touches when they sit in one group", () => {
    const { hook } = mount(withPieces());

    $("stage").dispatchEvent(pointer("pointerdown", 450, 310, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 460, 360));
    window.dispatchEvent(pointer("pointerup", 460, 360));

    expect([...hook.chosen]).toEqual(["first", "second"]);
    expect($("done").dataset.chosen).toBe(undefined);
  });

  it("chooses the groups, not their steps, when the box touches two groups", () => {
    const { hook } = mount(withPieces());

    $("stage").dispatchEvent(pointer("pointerdown", 50, 20, { shiftKey: true }));
    window.dispatchEvent(pointer("pointermove", 450, 270));
    window.dispatchEvent(pointer("pointerup", 450, 270));

    expect([...hook.chosen]).toEqual(["work", "done"]);
  });

  it("moves only the groups among what is chosen, and places only them", () => {
    const { pushed } = mount(withPieces());
    click($("grip"), { shiftKey: true });
    click($("done").querySelector("[data-grip]"), { shiftKey: true });
    click($("first"), { shiftKey: true });

    $("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 40, 30));
    window.dispatchEvent(pointer("pointerup", 40, 30));

    const [[, { places }]] = sent(pushed, "graph_place_many");
    expect(places.map((place) => place.id)).toEqual(["work", "done"]);
  });

  it("asks in the parts' words when steps are among what Delete removes, and sends them all", () => {
    const el = withPieces();
    el.insertAdjacentHTML(
      "afterbegin",
      '<div data-graph-ask data-keep="Keep them" data-remove="Remove" hidden></div>',
    );
    el.dataset.askRemoveMany = "Remove these {count} groups?";
    el.dataset.askRemoveParts = "Remove these {count} parts?";
    const { pushed } = mount(el);
    click($("grip"), { shiftKey: true });
    click($("first"), { shiftKey: true });

    document.body.dispatchEvent(key("Delete"));
    expect(el.querySelector("[data-graph-ask]").textContent).toContain("Remove these 2 parts?");

    el.querySelector("[data-graph-ask='remove']").click();
    expect(sent(pushed, "graph_remove_many")).toEqual([
      ["graph_remove_many", { ids: ["work", "first"] }],
    ]);
  });

  it("adds a Layers row's part with Shift-click, and marks the row", () => {
    const el = withPieces();
    el.insertAdjacentHTML(
      "afterend",
      `<ul data-graph-tree data-editable="true">
        <li id="row-first" data-tree-row="first" data-tree-type="node">
          <button id="pick-first" data-tree-pick>First</button>
        </li>
        <li id="row-second" data-tree-row="second" data-tree-type="node">
          <button id="pick-second" data-tree-pick>Second</button>
        </li>
      </ul>`,
    );
    const { hook } = mount(el);
    $("viewport").scrollTo = () => {};

    click($("pick-first"), { shiftKey: true });
    click($("pick-second"), { metaKey: true });

    expect([...hook.chosen]).toEqual(["first", "second"]);
    expect($("row-first").dataset.chosen).toBe("true");
    expect($("second").dataset.chosen).toBe("true");

    click($("pick-first"));
    expect(hook.chosen.size).toBe(0);
    expect($("row-second").dataset.chosen).toBe(undefined);
  });
});

describe("PbGraph grows the stage under a drag, within bounds", () => {
  it("grows it to hold the card, never more than 1600 px past the server's size", () => {
    const { hook } = mount(markup());

    hook.grow({ cards: ["work"], dx: 1000, dy: 0 });
    expect($("stage").style.width).toBe("1522px");

    hook.grow({ cards: ["work"], dx: 50000, dy: 50000 });
    expect($("stage").style.width).toBe("2800px");
    expect($("stage").style.height).toBe("2400px");
  });
});

describe("PbGraph keeps the room a drag scrolled into", () => {
  it("keeps the stage as large as what is in view when a drag ends, and after a patch", () => {
    const { hook } = mount(markup());
    const viewport = $("viewport");
    viewport.scrollLeft = 1500;
    viewport.scrollTop = 900;

    hook.shrink();
    expect($("stage").style.width).toBe("1200px");
    expect(Number.parseInt($("stage").style.minWidth, 10)).toBeGreaterThanOrEqual(1500);
    expect(Number.parseInt($("stage").style.minHeight, 10)).toBeGreaterThanOrEqual(900);

    $("stage").style.minWidth = "";
    hook.updated();
    expect(Number.parseInt($("stage").style.minWidth, 10)).toBeGreaterThanOrEqual(1500);
  });
});

describe("PbGraph says why a move did nothing", () => {
  const withNote = (el) => {
    const note = document.createElement("p");
    note.id = "note";
    note.dataset.graphNote = "";
    el.prepend(note);
    el.dataset.noteWatching = "You are only watching.";
    el.dataset.noteOffline = "Not saved: offline.";
    return el;
  };

  it("says the page only watches when a card is pressed there", () => {
    const el = withNote(markup());
    el.dataset.editable = "false";
    const { pushed } = mount(el);

    $("grip").dispatchEvent(pointer("pointerdown", 120, 50));

    expect($("note").textContent).toBe("You are only watching.");
    expect($("note").dataset.shown).toBe("true");
    expect(pushed).toEqual([]);
  });

  it.each([
    ["F2", { key: "F2" }],
    ["Group", { key: "g", code: "KeyG", metaKey: true }],
    ["Cut", { key: "x", code: "KeyX", metaKey: true }],
    ["Duplicate", { key: "d", code: "KeyD", metaKey: true }],
  ])("says the page only watches on %s with a part chosen, and nothing with none", (_name, init) => {
    const el = withNote(markup());
    el.dataset.editable = "false";
    const { pushed } = mount(el);
    const press = () =>
      document.body.dispatchEvent(
        new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...init }),
      );

    press();
    expect($("note").dataset.shown).toBeUndefined();

    el.querySelector("[data-card]").dataset.selected = "";
    press();
    expect($("note").textContent).toBe("You are only watching.");
    expect($("note").dataset.shown).toBe("true");
    expect(pushed).toEqual([]);
  });

  it("says the page only watches when a step or a library entry is dragged there", () => {
    const el = withNote(withPieces());
    el.dataset.editable = "false";
    const { pushed } = mount(el);
    const said = () => {
      const text = $("note").textContent;
      $("note").textContent = "";
      delete $("note").dataset.shown;
      return text;
    };

    $("lone").dispatchEvent(pointer("pointerdown", 450, 100));
    expect(said()).toBe("");
    window.dispatchEvent(pointer("pointermove", 480, 200));
    expect(said()).toBe("You are only watching.");
    window.dispatchEvent(pointer("pointerup", 480, 200));

    $("tile").dispatchEvent(pointer("pointerdown", 450, 100));
    window.dispatchEvent(pointer("pointermove", 500, 200));
    expect(said()).toBe("You are only watching.");
    window.dispatchEvent(pointer("pointerup", 500, 200));

    expect(document.querySelector("[data-graph-ghost]")).toBe(null);
    expect(pushed).toEqual([]);
  });

  it("says the move was not saved when the server never answers the release", async () => {
    const pushed = [];
    const el = withNote(markup());
    const hook = Object.create(hooks.PbGraph);
    hook.el = el;
    hook.pushEvent = (event, payload) => {
      pushed.push([event, payload]);
      return event === "graph_place" ? Promise.reject(new Error("offline")) : new Promise(() => {});
    };
    hook.handleEvent = () => {};
    hook.mounted();
    live.push(hook);

    $("grip").dispatchEvent(pointer("pointerdown", 120, 50));
    window.dispatchEvent(pointer("pointermove", 220, 150));
    window.dispatchEvent(pointer("pointerup", 220, 150));
    await settled();

    expect($("work").style.transform).toBe("");
    expect($("note").textContent).toBe("Not saved: offline.");
  });
});

describe("PbGraph selects no page text while a hand gesture runs", () => {
  it("refuses the browser's text selection during a pan, and allows it at rest", () => {
    mount(markup());
    const select = () => {
      const event = new Event("selectstart", { bubbles: true, cancelable: true });
      $("work").dispatchEvent(event);
      return event.defaultPrevented;
    };

    expect(select()).toBe(false);
    $("stage").dispatchEvent(pointer("pointerdown", 900, 700));
    window.dispatchEvent(pointer("pointermove", 850, 650));
    expect(select()).toBe(true);
    window.dispatchEvent(pointer("pointerup", 850, 650));
    expect(select()).toBe(false);
  });
});

describe("PbGraph moves the chosen container with the arrow keys", () => {
  it("moves it 8 px a press, 32 px with Shift, and places it once the keys rest", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(markup());
    $("work").dataset.selected = "true";

    for (let i = 0; i < 3; i++) document.body.dispatchEvent(key("ArrowRight"));
    const down = key("ArrowDown", { shiftKey: true });
    document.body.dispatchEvent(down);

    expect(down.defaultPrevented).toBe(true);
    expect($("work").style.transform).toBe("translate(24px, 32px)");
    expect(sent(pushed, "graph_place")).toEqual([]);

    vi.advanceTimersByTime(300);
    document.body.dispatchEvent(key("ArrowLeft"));
    vi.advanceTimersByTime(300);
    expect(sent(pushed, "graph_place")).toEqual([]);

    vi.advanceTimersByTime(300);
    expect(sent(pushed, "graph_place")).toEqual([["graph_place", { id: "work", x: 116, y: 72 }]]);
  });

  it("stays where it is when the arrow folds, opens or walks the rows of Layers", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(markup());
    $("work").dataset.selected = "true";
    document.body.insertAdjacentHTML(
      "beforeend",
      `<div data-graph-tree data-editable="true">
        <div data-tree-row="work" data-tree-type="container" aria-expanded="true" tabindex="0">
          <button data-tree-toggle></button>
        </div>
      </div>`,
    );
    const row = document.querySelector("[data-tree-row]");
    const toggled = vi.fn();
    row.querySelector("[data-tree-toggle]").addEventListener("click", toggled);
    row.focus();

    row.dispatchEvent(key("ArrowLeft"));
    row.setAttribute("aria-expanded", "false");
    row.dispatchEvent(key("ArrowRight"));
    row.dispatchEvent(key("ArrowDown"));
    vi.advanceTimersByTime(1000);

    expect(toggled).toHaveBeenCalledTimes(2);
    expect($("work").style.transform).toBe("");
    expect(sent(pushed, "graph_place")).toEqual([]);
  });

  it("moves the card just pressed, before the server has marked it chosen", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { hook } = mount(markup());
    $("done").dataset.selected = "true";

    $("grip").dispatchEvent(new MouseEvent("click", { bubbles: true }));
    document.body.dispatchEvent(key("ArrowRight"));

    expect($("work").style.transform).toMatch(/^translate\(8px/);
    expect($("done").style.transform).toBe("");

    vi.advanceTimersByTime(1000);
    delete $("done").dataset.selected;
    $("work").dataset.selected = "true";
    hook.updated();
    expect(hook.pressed).toBe(null);
  });

  it("leaves the keys alone while typing, with nothing chosen, or for a viewer", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const el = markup();
    const { pushed } = mount(el);

    const plain = key("ArrowRight");
    document.body.dispatchEvent(plain);
    expect(plain.defaultPrevented).toBe(false);

    $("work").dataset.selected = "true";
    const input = document.createElement("input");
    document.body.appendChild(input);
    input.dispatchEvent(key("ArrowRight"));

    el.dataset.editable = "false";
    document.body.dispatchEvent(key("ArrowRight"));
    vi.advanceTimersByTime(1000);

    expect($("work").style.transform).toBe("");
    expect(pushed).toEqual([]);
  });
});

describe("PbGraph scrolls a new container into view", () => {
  it("scrolls the least it takes to a container out of view, and leaves one in view alone", () => {
    const handlers = {};
    const el = markup();
    const hook = Object.create(hooks.PbGraph);
    hook.el = el;
    hook.pushEvent = () => Promise.resolve({ ok: true });
    hook.handleEvent = (name, fun) => (handlers[name] = fun);
    hook.mounted();
    live.push(hook);

    const viewport = $("viewport");
    Object.defineProperty(viewport, "clientWidth", { value: 400 });
    Object.defineProperty(viewport, "clientHeight", { value: 200 });
    const calls = [];
    viewport.scrollTo = (to) => calls.push(to);

    handlers["pb:graph-reveal"]({ id: "work" });
    handlers["pb:graph-reveal"]({ id: "done" });

    expect(calls.length).toBe(1);
    expect(calls[0].left).toBe(430 + 262 + 32 - 400);
    expect(calls[0].top).toBe(260 + 120 + 32 - 200);
  });
});

describe("PbGraph's grouping keys", () => {
  it("groups what is chosen with ⌘G and ungroups the selected group with ⇧⌘G", () => {
    const { hook, pushed } = mount(markup());
    hook.chosen = new Set(["work", "done"]);

    const group = key("g", { code: "KeyG", metaKey: true });
    document.body.dispatchEvent(group);
    expect(group.defaultPrevented).toBe(true);
    expect(sent(pushed, "graph_group")).toEqual([["graph_group", { ids: ["work", "done"] }]]);

    hook.chosen = new Set();
    $("done").dataset.selected = "true";
    document.body.dispatchEvent(key("G", { code: "KeyG", metaKey: true, shiftKey: true }));
    expect(sent(pushed, "graph_ungroup")).toEqual([["graph_ungroup", { id: "done" }]]);
  });

  it("takes no grouping key in a field, or on a page that only watches", () => {
    const el = markup();
    const { pushed } = mount(el);
    $("work").dataset.selected = "true";
    const field = document.createElement("input");
    document.body.appendChild(field);

    field.dispatchEvent(key("g", { code: "KeyG", metaKey: true }));
    el.dataset.editable = "false";
    document.body.dispatchEvent(key("g", { code: "KeyG", metaKey: true }));
    expect(sent(pushed, "graph_group")).toEqual([]);
  });

  it("steps into a group with Enter and out to the group a step sits in with Shift+Enter", () => {
    const { pushed } = mount(withPieces());
    $("done").dataset.selected = "true";

    const enter = key("Enter");
    document.body.dispatchEvent(enter);
    expect(enter.defaultPrevented).toBe(true);

    delete $("done").dataset.selected;
    $("first").dataset.selected = "true";
    document.body.dispatchEvent(key("Enter"));
    $("first").dispatchEvent(key("Enter", { shiftKey: true }));

    expect(sent(pushed, "graph_step")).toEqual([
      ["graph_step", { id: "done", to: "in" }],
      ["graph_step", { id: "first", to: "out" }],
    ]);
  });

  it("leaves Enter to a focused port or button", () => {
    const { pushed } = mount(markup());
    $("work").dataset.selected = "true";
    const port = document.createElement("button");
    port.dataset.port = "";
    $("work").appendChild(port);

    const button = document.createElement("button");
    document.body.appendChild(button);

    port.dispatchEvent(key("Enter"));
    const enter = key("Enter");
    button.dispatchEvent(enter);
    expect(enter.defaultPrevented).toBe(false);
    expect(sent(pushed, "graph_step")).toEqual([]);
  });

  it("opens the name field over the selected group with F2, and Enter renames it", () => {
    const { pushed } = mount(markup());
    $("work").dataset.selected = "true";
    $("work").dataset.label = "Work";

    document.body.dispatchEvent(key("F2"));
    const field = document.querySelector("[data-tree-rename]");
    expect(field.value).toBe("Work");

    field.value = "Do it";
    field.dispatchEvent(key("Enter"));
    expect(sent(pushed, "tree_rename")).toEqual([
      ["tree_rename", { type: "container", id: "work", value: "Do it" }],
    ]);
  });
});

describe("PbGraph's keys while a window is open over it", () => {
  const KEYS = [
    { key: "ArrowRight", code: "ArrowRight" },
    { key: "Delete", code: "Delete" },
    { key: "d", code: "KeyD", metaKey: true },
    { key: "v", code: "KeyV", metaKey: true },
    { key: "g", code: "KeyG", metaKey: true },
    { key: "F2", code: "F2" },
    { key: "@", code: "Digit2", shiftKey: true },
    { key: " ", code: "Space" },
    { key: "Tab", code: "Tab" },
  ];

  it("leaves every one of them to the window, and takes them again after it", () => {
    const { hook, pushed } = mount(markup());
    $("work").dataset.selected = "true";
    hook.chosen = new Set(["work", "done"]);
    const shade = document.createElement("div");
    shade.dataset.pbModal = "";
    document.body.append(shade);
    const press = (init) => {
      const event = new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...init });
      document.body.dispatchEvent(event);
      return event.defaultPrevented;
    };

    expect(KEYS.filter(press)).toEqual([]);
    expect(pushed).toEqual([]);
    expect($("viewport").dataset.spaceHeld).toBeUndefined();

    shade.remove();
    expect(press(KEYS[2])).toBe(true);
    expect(pushed).toEqual([["graph_duplicate", { ids: ["work", "done"] }]]);
  });
});
