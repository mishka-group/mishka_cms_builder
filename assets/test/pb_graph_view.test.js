// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";
import {
  boxOf,
  centreOn,
  fitZoom,
  frameOf,
  miniScroll,
  zoomAbout,
} from "../js/pb_graph.js";

// The graph canvas with its air: the stage sits `AIR` px into the scroll area on each side, a
// card "work" at 100,40 and "done" at 430,260, and a minimap 150 by 100 px.
const AIR = 600;

function markup(zoom = 100) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div id="viewport" data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div id="air" data-graph-air style="padding:${AIR}px">
          <div id="stage" data-graph-stage data-zoom="${zoom}" data-w="1000" data-h="600"
            data-min="30" data-max="150" data-step="10"
            style="--pb-graph-zoom:${zoom / 100}; width:1000px; height:600px">
            <svg id="svg"></svg>
            <section id="work" data-card data-id="work" data-x="100" data-y="40"
              style="left:100px; top:40px; width:262px; height:120px">
              <button id="grip" data-grip>Work</button>
            </section>
            <section id="done" data-card data-id="done" data-x="430" data-y="260"
              data-selected style="left:430px; top:260px; width:262px; height:120px">
              <button data-grip>Done</button>
            </section>
          </div>
        </div>
      </div>
      <div id="map" data-minimap><span id="frame" data-minimap-frame></span></div>
      <span id="pb-graph-zoom-label">${zoom}%</span>
    </div>`;

  const viewport = document.getElementById("viewport");
  Object.defineProperty(viewport, "clientWidth", { configurable: true, value: 600 });
  Object.defineProperty(viewport, "clientHeight", { value: 400 });
  viewport.getBoundingClientRect = () => ({ left: 0, top: 0, right: 600, bottom: 400 });
  const stage = document.getElementById("stage");
  stage.getBoundingClientRect = () => ({
    left: AIR - viewport.scrollLeft,
    top: AIR - viewport.scrollTop,
  });
  document.getElementById("map").getBoundingClientRect = () => ({
    left: 1000,
    top: 500,
    width: 150,
    height: 100,
  });
  return document.getElementById("pb-graph");
}

const live = [];

function mount(el) {
  const pushed = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = el;
  hook.pushEvent = (event, payload) => {
    pushed.push([event, payload]);
    return Promise.resolve({ ok: true });
  };
  hook.handleEvent = () => {};
  hook.mounted();
  live.push(hook);
  return { hook, pushed };
}

const pointer = (type, x, y, extra = {}) =>
  new PointerEvent(type, { bubbles: true, button: 0, pointerId: 1, clientX: x, clientY: y, ...extra });

const $ = (id) => document.getElementById(id);

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  vi.useRealTimers();
  document.body.innerHTML = "";
});

describe("the view's arithmetic", () => {
  it("keeps the stage point under the pointer when the stage sits in air", () => {
    const scroll = zoomAbout({ scroll: 700, offset: 100, from: 1, to: 2, air: 600 });
    expect((scroll + 100 - 600) / 2).toBe(200);
  });

  it("boxes several cards, and nothing in none", () => {
    expect(boxOf([])).toBe(null);
    expect(
      boxOf([
        { x: 100, y: 40, w: 262, h: 120 },
        { x: 430, y: 260, w: 262, h: 120 },
      ]),
    ).toEqual({ x: 100, y: 40, w: 592, h: 340 });
  });

  it("centres a box in the view, and never scrolls before the start", () => {
    const box = { x: 100, y: 40, w: 200, h: 100 };
    expect(centreOn({ box, zoom: 1, air: [600, 600], vw: 600, vh: 400 })).toEqual([500, 490]);
    expect(centreOn({ box, zoom: 1, air: [0, 0], vw: 600, vh: 400 })).toEqual([0, 0]);
  });

  it("puts the start of a box too long for the view near the view's start, not its middle", () => {
    const box = { x: 100, y: 40, w: 200, h: 3000 };
    expect(centreOn({ box, zoom: 1, air: [600, 600], vw: 600, vh: 400, pad: 32 })).toEqual([
      500, 608,
    ]);
  });

  it("never fits below the least readable zoom, so a long stage scrolls instead", () => {
    expect(
      fitZoom({ w: 600, h: 3000, vw: 600, vh: 400, min: 10, max: 150, step: 10, least: 60 }),
    ).toBe(60);
    expect(
      fitZoom({ w: 600, h: 300, vw: 600, vh: 400, min: 10, max: 150, step: 10, least: 60 }),
    ).toBe(100);
    expect(
      fitZoom({ w: 600, h: 3000, vw: 600, vh: 400, min: 10, max: 40, step: 10, least: 60 }),
    ).toBe(40);
  });

  it("fits a box with room to spare round it", () => {
    expect(fitZoom({ w: 600, h: 100, vw: 600, vh: 400, min: 30, max: 150, step: 10 })).toBe(100);
    expect(
      fitZoom({ w: 600, h: 100, vw: 600, vh: 400, min: 30, max: 150, step: 10, pad: 32 }),
    ).toBe(80);
  });

  it("turns a minimap point into the scroll that centres it", () => {
    expect(
      miniScroll({ fx: 0.5, fy: 0.5, w: 1000, h: 600, zoom: 1, air: [600, 600], vw: 600, vh: 400 }),
    ).toEqual([800, 700]);
  });

  it("draws the frame of the view on the map, clipped to it", () => {
    expect(
      frameOf({ scroll: [600, 600], view: [500, 300], w: 1000, h: 600, zoom: 1, air: [600, 600] }),
    ).toEqual({ left: 0, top: 0, width: 50, height: 50 });
    expect(
      frameOf({ scroll: [300, 600], view: [500, 300], w: 1000, h: 600, zoom: 1, air: [600, 600] }),
    ).toEqual({ left: 0, top: 0, width: 20, height: 50 });
  });
});

describe("PbGraph's view", () => {
  it("opens on the cards, not on the air round them", () => {
    mount(markup());
    const viewport = $("viewport");
    expect(viewport.scrollLeft).toBeGreaterThanOrEqual(AIR);
    expect(viewport.scrollTop).toBeGreaterThanOrEqual(AIR - 40);
  });

  it("keeps what was in view when the view itself gets shorter, a bar the person opened over it", () => {
    let observed;
    globalThis.ResizeObserver = class {
      constructor(callback) {
        observed = callback;
      }
      observe() {}
      disconnect() {}
    };
    const el = markup();
    const viewport = document.getElementById("viewport");
    mount(el);
    const top = viewport.scrollTop;

    document.body.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));
    document.getElementById("air").style.padding = `${AIR - 60}px`;
    observed();

    expect(viewport.scrollTop).toBe(top - 60);
    delete globalThis.ResizeObserver;
  });

  it("keeps the middle of the view when the view gets wider, a side panel the person folded", () => {
    let observed;
    globalThis.ResizeObserver = class {
      constructor(callback) {
        observed = callback;
      }
      observe() {}
      disconnect() {}
    };
    const el = markup();
    const viewport = $("viewport");
    let width = 600;
    Object.defineProperty(viewport, "clientWidth", { configurable: true, get: () => width });
    mount(el);
    const middle = viewport.scrollLeft + width / 2 - AIR;

    document.body.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true }));
    width = 860;
    $("air").style.padding = `${AIR}px ${AIR}px ${AIR}px ${AIR + 260}px`;
    observed();

    expect(viewport.scrollLeft + width / 2 - (AIR + 260)).toBe(middle);
    delete globalThis.ResizeObserver;
  });

  it("pans from a card while Space is held, and moves no card", () => {
    const { pushed } = mount(markup());
    const viewport = $("viewport");
    const left = viewport.scrollLeft;

    window.dispatchEvent(new KeyboardEvent("keydown", { code: "Space", key: " " }));
    $("grip").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 250, 200));
    window.dispatchEvent(pointer("pointerup", 250, 200));
    window.dispatchEvent(new KeyboardEvent("keyup", { code: "Space", key: " " }));

    expect(viewport.scrollLeft).toBe(left + 50);
    expect($("work").style.transform).toBe("");
    expect(pushed.filter(([event]) => event === "graph_place")).toEqual([]);
  });

  it("pans with the middle button from anywhere", () => {
    mount(markup());
    const viewport = $("viewport");
    const top = viewport.scrollTop;

    $("grip").dispatchEvent(pointer("pointerdown", 300, 200, { button: 1 }));
    window.dispatchEvent(pointer("pointermove", 300, 140, { button: 1 }));
    window.dispatchEvent(pointer("pointerup", 300, 140, { button: 1 }));

    expect(viewport.scrollTop).toBe(top + 60);
  });

  it("moves the view where the minimap is pressed, and on with a drag in it", () => {
    mount(markup());
    const viewport = $("viewport");

    $("map").dispatchEvent(pointer("pointerdown", 1075, 550));
    expect([viewport.scrollLeft, viewport.scrollTop]).toEqual([800, 700]);

    window.dispatchEvent(pointer("pointermove", 1000, 500));
    expect([viewport.scrollLeft, viewport.scrollTop]).toEqual([300, 400]);
    window.dispatchEvent(pointer("pointerup", 1000, 500));

    window.dispatchEvent(pointer("pointermove", 1075, 550));
    expect([viewport.scrollLeft, viewport.scrollTop]).toEqual([300, 400]);
  });

  it("says once that the person moved the view by hand, by the stage or the minimap", () => {
    const el = markup();
    el.dataset.panEvent = "map_moved";
    const { pushed } = mount(el);

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointerup", 300, 200));
    expect(pushed).toEqual([]);

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 260, 200));
    window.dispatchEvent(pointer("pointermove", 220, 200));
    window.dispatchEvent(pointer("pointerup", 220, 200));
    expect(pushed).toEqual([["map_moved", {}]]);

    $("map").dispatchEvent(pointer("pointerdown", 1075, 550));
    window.dispatchEvent(pointer("pointermove", 1000, 500));
    window.dispatchEvent(pointer("pointerup", 1000, 500));
    expect(pushed).toEqual([
      ["map_moved", {}],
      ["map_moved", {}],
    ]);
  });

  it("says nothing of a moved view to a page that did not ask", () => {
    const { pushed } = mount(markup());

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 220, 200));
    window.dispatchEvent(pointer("pointerup", 220, 200));

    expect(pushed).toEqual([]);
  });

  it("fits the selected card on ⇧2, drawing the zoom at once and telling the server", () => {
    const { pushed } = mount(markup());

    window.dispatchEvent(new KeyboardEvent("keydown", { code: "Digit2", key: "@", shiftKey: true }));

    expect($("stage").dataset.zoom).toBe("150");
    expect(pushed).toEqual([["graph_zoom", { zoom: 150 }]]);
  });

  it("fits every card on the server's fit, their middle at the view's middle", () => {
    const { hook, pushed } = mount(markup());
    hook.fit();
    expect(pushed).toEqual([["graph_zoom", { zoom: 90 }]]);

    const viewport = $("viewport");
    const zoom = 0.9;
    const middle = [AIR + ((100 + 692) / 2) * zoom, AIR + ((40 + 380) / 2) * zoom];
    expect(viewport.scrollLeft + 300).toBeCloseTo(middle[0], 0);
    expect(viewport.scrollTop + 200).toBeCloseTo(middle[1], 0);
  });
});

describe("PbGraph opening on a graph larger than the view", () => {
  function large(x = 600, y = 300) {
    const el = markup();
    const far = document.createElement("section");
    far.dataset.card = "";
    far.dataset.id = "far";
    far.dataset.x = String(x);
    far.dataset.y = String(y);
    far.style.cssText = `left:${x}px; top:${y}px; width:262px; height:120px`;
    $("stage").appendChild(far);
    return el;
  }

  it("zooms out until every card is in view, and tells the server the zoom", () => {
    const { pushed } = mount(large());
    const zoom = Number($("stage").dataset.zoom) / 100;
    const viewport = $("viewport");

    expect(zoom).toBeLessThan(1);
    expect(pushed).toEqual([["graph_zoom", { zoom: zoom * 100 }]]);
    for (const [x, y, w, h] of [[100, 40, 262, 120], [600, 300, 262, 120]]) {
      expect(AIR + x * zoom).toBeGreaterThanOrEqual(viewport.scrollLeft);
      expect(AIR + y * zoom).toBeGreaterThanOrEqual(viewport.scrollTop);
      expect(AIR + (x + w) * zoom).toBeLessThanOrEqual(viewport.scrollLeft + 600);
      expect(AIR + (y + h) * zoom).toBeLessThanOrEqual(viewport.scrollTop + 400);
    }
  });

  it("stops at a zoom the cards can be read at, and opens on the first card", () => {
    const { pushed } = mount(large(1200, 3000));
    const viewport = $("viewport");

    expect($("stage").dataset.zoom).toBe("60");
    expect(pushed).toEqual([["graph_zoom", { zoom: 60 }]]);
    expect(AIR + 40 * 0.6).toBeGreaterThanOrEqual(viewport.scrollTop);
    expect(AIR + (40 + 120) * 0.6).toBeLessThanOrEqual(viewport.scrollTop + 400);
  });

  it("a fit asked for that still leaves cards out says so; one that shows them all says nothing", () => {
    const say = (el) => {
      el.dataset.noteFitLeast = "Some groups are off screen.";
      const note = document.createElement("p");
      note.dataset.graphNote = "";
      el.append(note);
      return el;
    };

    const { hook } = mount(say(large(1200, 9000)));
    const least = $("stage").dataset.min;
    hook.fit();
    expect(document.querySelector("[data-graph-note]").dataset.shown).toBeUndefined();
    hook.fit(null, { say: true });
    expect($("stage").dataset.zoom).toBe(least);
    expect(document.querySelector("[data-graph-note]").textContent).toBe("Some groups are off screen.");
    expect(document.querySelector("[data-graph-note]").dataset.shown).toBe("true");

    for (const hook of live.splice(0)) hook.destroyed();
    const fits = mount(say(markup()));
    fits.hook.fit(null, { say: true });
    expect(document.querySelector("[data-graph-note]").dataset.shown).toBeUndefined();
  });

  it("a fit asked for goes below the readable zoom to show every card, and says nothing", () => {
    const el = large(600, 900);
    $("stage").dataset.min = "10";
    el.dataset.noteFitLeast = "Some groups are off screen.";
    const note = document.createElement("p");
    note.dataset.graphNote = "";
    el.append(note);
    const { hook } = mount(el);
    const viewport = $("viewport");

    hook.fit();
    expect($("stage").dataset.zoom).toBe("60");

    hook.fit(null, { say: true });
    const zoom = Number($("stage").dataset.zoom) / 100;
    expect(zoom).toBeLessThan(0.6);
    for (const [x, y, w, h] of [[100, 40, 262, 120], [600, 900, 262, 120]]) {
      expect(AIR + x * zoom).toBeGreaterThanOrEqual(viewport.scrollLeft);
      expect(AIR + y * zoom).toBeGreaterThanOrEqual(viewport.scrollTop);
      expect(AIR + (x + w) * zoom).toBeLessThanOrEqual(viewport.scrollLeft + 600);
      expect(AIR + (y + h) * zoom).toBeLessThanOrEqual(viewport.scrollTop + 400);
    }
    expect(note.dataset.shown).toBeUndefined();
  });

  it("keeps the zoom it had when every card already fits", () => {
    const { pushed } = mount(markup());
    expect($("stage").dataset.zoom).toBe("100");
    expect(pushed).toEqual([]);
  });
});
