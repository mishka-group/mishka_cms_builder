// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";
import { fitZoom, labelAt, landed, pathOf, readPoints, stretch } from "../js/pb_graph.js";

// The graph canvas as `GraphCanvas` draws it: a stage with the card "work" (a node "fetch" in it,
// and the container "inner" inside it), the card "done", a line from "work" to "done" with its
// label, a line from the node "fetch" to "done", and a line between two other cards.
function markup(zoom = 100) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div data-graph-stage data-zoom="${zoom}" data-w="1200" data-h="800" data-min="60"
          data-max="130" data-step="10">
          <svg>
            <path id="pipe" data-edge="p1" data-from="work" data-to="done"
              data-points="370,100 400,100 400,300 430,300" data-from-side="right"
              data-to-side="left" d="M370 100 H400 V300 H430"></path>
            <path id="node-pipe" data-edge="p2" data-from="fetch" data-to="done"
              data-points="350,80 400,80 400,300 430,300" data-from-side="right"
              data-to-side="left" d="M350 80 H400 V300 H430"></path>
            <path id="other" data-edge="p3" data-from="a" data-to="b"
              data-points="0,0 10,0" data-from-side="right" data-to-side="left" d="M0 0 H10"></path>
          </svg>
          <button id="label" data-label-for="p1" style="left: 400px; top: 200px"></button>
          <section id="card" data-card data-id="work" data-x="100" data-y="40">
            <button id="grip" data-grip>Work</button>
            <button data-graph-node="fetch">Fetch</button>
          </section>
          <section id="inner" data-card data-id="inner" data-parent="work" data-x="110" data-y="140">
            <button data-grip="false">Inner</button>
          </section>
          <section id="done" data-card data-id="done" data-x="430" data-y="260">
            <button data-grip>Done</button>
          </section>
        </div>
      </div>
    </div>`;
  return document.getElementById("pb-graph");
}

// A hook over `el` whose pushes answer with `answer(event, payload)`, in a promise as LiveView's
// own `pushEvent` does.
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
  return { hook, pushed };
}

const pointer = (type, x, y) =>
  new PointerEvent(type, { bubbles: true, button: 0, clientX: x, clientY: y });

const settled = () => new Promise((resolve) => setTimeout(resolve, 0));
const d = (id) => document.getElementById(id).getAttribute("d");
const places = (pushed) => pushed.filter(([event]) => event === "graph_place");

afterEach(() => {
  vi.useRealTimers();
  document.body.innerHTML = "";
});

describe("fitZoom", () => {
  it("is the largest step at which the stage fits, inside the range", () => {
    expect(fitZoom({ w: 1200, h: 800, vw: 600, vh: 400, min: 60, max: 130, step: 10 })).toBe(60);
    expect(fitZoom({ w: 1000, h: 500, vw: 870, vh: 900, min: 60, max: 130, step: 10 })).toBe(80);
    expect(fitZoom({ w: 300, h: 200, vw: 900, vh: 900, min: 60, max: 130, step: 10 })).toBe(130);
    expect(fitZoom({ w: 0, h: 200, vw: 900, vh: 900, min: 60, max: 130, step: 10 })).toBe(null);
  });
});

describe("landed", () => {
  it("is the start plus the pointer's travel in stage pixels, left of and above zero too", () => {
    expect(landed({ x: 100, y: 40, dx: 60, dy: 30, zoom: 0.5 })).toEqual({ x: 220, y: 100 });
    expect(landed({ x: 20, y: 20, dx: -200, dy: -200, zoom: 1 })).toEqual({ x: -180, y: -180 });
  });
});

describe("stretch", () => {
  const side = {
    points: [
      [370, 100],
      [400, 100],
      [400, 300],
      [430, 300],
    ],
    fromSide: "right",
    toSide: "left",
  };

  const straight = (points) =>
    points.slice(1).every(([x, y], i) => x === points[i][0] || y === points[i][1]);

  it("moves the source end, and the corner next to it keeps the first leg straight", () => {
    const points = stretch({ ...side, from: true, to: false, dx: 50, dy: 30 });

    expect(points).toEqual([
      [420, 130],
      [400, 130],
      [400, 300],
      [430, 300],
    ]);
    expect(straight(points)).toBe(true);
  });

  it("moves the target end, and a line out of a bottom port bends across", () => {
    const down = {
      points: [
        [100, 200],
        [100, 250],
        [300, 250],
        [300, 300],
      ],
      fromSide: "bottom",
      toSide: "top",
    };

    expect(stretch({ ...side, from: false, to: true, dx: 10, dy: -40 })).toEqual([
      [370, 100],
      [400, 100],
      [400, 260],
      [440, 260],
    ]);
    expect(stretch({ ...down, from: true, to: false, dx: 40, dy: 10 })).toEqual([
      [140, 210],
      [140, 250],
      [300, 250],
      [300, 300],
    ]);
  });

  it("moves a line whose two ends moved as a whole, and bends a single leg in two", () => {
    expect(stretch({ ...side, from: true, to: true, dx: 5, dy: 5 })[0]).toEqual([375, 105]);

    const points = stretch({
      points: [
        [0, 0],
        [100, 0],
      ],
      fromSide: "right",
      toSide: "left",
      from: true,
      to: false,
      dx: 0,
      dy: 40,
    });

    expect(points).toEqual([
      [0, 40],
      [50, 40],
      [50, 0],
      [100, 0],
    ]);
    expect(straight(points)).toBe(true);
  });

  it("is drawn and labelled as the server draws it", () => {
    expect(pathOf(side.points)).toBe("M370 100 H400 V300 H430");
    expect(
      pathOf([
        [0, 0],
        [10, 20],
      ]),
    ).toBe("M0 0 L10 20");
    expect(labelAt(side.points)).toEqual([400, 200]);
    expect(readPoints("1,2 3,4")).toEqual([
      [1, 2],
      [3, 4],
    ]);
  });
});

describe("PbGraph's container drag", () => {
  it("moves the card and every card inside it, and stretches every line joined to them", () => {
    const { pushed } = mount(markup(50));

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 40, 30));
    window.dispatchEvent(pointer("pointermove", 70, 40));

    expect(document.getElementById("card").style.transform).toBe("translate(120px, 60px)");
    expect(document.getElementById("inner").style.transform).toBe("translate(120px, 60px)");
    expect(document.getElementById("done").style.transform).toBe("");

    expect(d("pipe")).toBe("M490 160 H400 V300 H430");
    expect(d("node-pipe")).toBe("M470 140 H400 V300 H430");
    expect(d("other")).toBe("M0 0 H10");
    expect(document.getElementById("pipe").hasAttribute("data-dimmed")).toBe(false);
    expect(document.getElementById("label").style.top).toBe("230px");
    expect(places(pushed)).toEqual([]);
  });

  it("asks the server for the lines as it goes, one at a time, and draws its answer", async () => {
    // The clock stands still, so the next question waits for its 50 ms however slow the machine is.
    vi.useFakeTimers({ toFake: ["Date"] });
    const route = {
      d: "M500 160 H520 V300 H430",
      points: [
        [500, 160],
        [520, 160],
        [520, 300],
        [430, 300],
      ],
      label: [520, 230],
    };

    const { pushed } = mount(markup(), (event, payload) =>
      event === "graph_drag" ? { routes: { p1: route }, seq: payload.seq } : { ok: true },
    );

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 130, 60));
    window.dispatchEvent(pointer("pointermove", 131, 60));

    expect(pushed).toEqual([["graph_drag", { ids: ["work"], dx: 130, dy: 60, seq: 1 }]]);

    await settled();
    expect(d("pipe")).toBe("M501 160 H520 V300 H430");
    expect(document.getElementById("label").style.left).toBe("520px");

    window.dispatchEvent(pointer("pointermove", 140, 60));
    expect(d("pipe")).toBe("M510 160 H520 V300 H430");
  });

  it("drops an answer older than one already drawn", () => {
    const { hook } = mount(markup());
    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 100, 0));

    const drag = hook.drag;

    const line = (x) => ({
      d: "",
      points: [
        [x, 100],
        [600, 100],
        [600, 300],
        [430, 300],
      ],
      label: [600, 200],
    });

    hook.routed(drag, { routes: { p1: line(470) }, seq: 2 }, [100, 0]);
    hook.routed(drag, { routes: { p1: line(999) }, seq: 1 }, [100, 0]);

    expect(d("pipe")).toBe("M470 100 H600 V300 H430");
  });

  it("pushes once on release and leaves the card where the server's patch draws it", async () => {
    const { pushed } = mount(markup(50));
    const card = document.getElementById("card");

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 70, 40));
    window.dispatchEvent(pointer("pointerup", 70, 40));

    expect(places(pushed)).toEqual([["graph_place", { id: "work", x: 220, y: 100 }]]);
    expect(card.style.transform).toBe("translate(120px, 60px)");

    await settled();
    expect(card.style.transform).toBe("");
    expect(card.hasAttribute("data-dragging")).toBe(false);
  });

  it("puts the card and its lines back when the server does not take the move", async () => {
    mount(markup(), (event) => (event === "graph_place" ? { ok: false } : { routes: {}, seq: 0 }));
    const card = document.getElementById("card");

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));
    window.dispatchEvent(pointer("pointerup", 200, 100));
    await settled();

    expect(card.style.transform).toBe("");
    expect(d("pipe")).toBe("M370 100 H400 V300 H430");
    expect(document.getElementById("label").style.left).toBe("400px");
  });

  it("puts them back when no answer comes, the socket being down", async () => {
    const { hook } = mount(markup());
    hook.pushEvent = () => Promise.reject(new Error("unable to push hook event"));

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));
    window.dispatchEvent(pointer("pointerup", 200, 100));
    await settled();

    expect(document.getElementById("card").style.transform).toBe("");
    expect(d("node-pipe")).toBe("M350 80 H400 V300 H430");
  });

  it("puts them back on Escape, and places nothing", () => {
    const { pushed } = mount(markup());

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));
    window.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));
    window.dispatchEvent(pointer("pointerup", 200, 100));

    expect(document.getElementById("card").style.transform).toBe("");
    expect(d("pipe")).toBe("M370 100 H400 V300 H430");
    expect(places(pushed)).toEqual([]);
  });

  it("keeps a drag drawn over a patch that arrives in the middle of it", () => {
    const { hook } = mount(markup());
    const card = document.getElementById("card");

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 50, 20));

    card.setAttribute("style", "left:100px; top:40px");
    document.getElementById("pipe").setAttribute("d", "M370 100 H400 V300 H430");
    hook.updated();

    expect(card.style.transform).toBe("translate(50px, 20px)");
    expect(d("pipe")).toBe("M420 120 H400 V300 H430");
  });

  it("puts back a drag whose release never came when the next press starts", () => {
    const { pushed } = mount(markup());
    const grip = document.getElementById("grip");

    grip.dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));
    grip.dispatchEvent(pointer("pointerdown", 0, 0));

    expect(document.getElementById("card").style.transform).toBe("");
    expect(d("pipe")).toBe("M370 100 H400 V300 H430");

    window.dispatchEvent(pointer("pointermove", 10, 0));
    window.dispatchEvent(pointer("pointerup", 10, 0));
    expect(places(pushed)).toEqual([["graph_place", { id: "work", x: 110, y: 40 }]]);
  });

  it("keeps the browser from starting a drag and drop of a node while a card moves", () => {
    mount(markup());

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));

    const dragstart = new Event("dragstart", { bubbles: true, cancelable: true });
    document.querySelector("[data-graph-node]").dispatchEvent(dragstart);

    expect(dragstart.defaultPrevented).toBe(true);
    expect(document.getElementById("card").style.transform).toBe("translate(200px, 100px)");
  });

  it("does not eat the next click when the release made none", async () => {
    const { hook } = mount(markup());

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 0, 0));
    window.dispatchEvent(pointer("pointermove", 200, 100));
    window.dispatchEvent(pointer("pointerup", 200, 100));
    await settled();

    expect(hook.swallowClick).toBe(false);
  });

  it("leaves a press that did not travel to the click", () => {
    const { pushed } = mount(markup());
    const grip = document.getElementById("grip");

    grip.dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 11, 11));
    window.dispatchEvent(pointer("pointerup", 11, 11));

    expect(pushed).toEqual([]);
  });

  it("does nothing for a viewer who may not edit", () => {
    const el = markup();
    el.dataset.editable = "false";
    const { pushed } = mount(el);

    document.getElementById("grip").dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 80, 80));
    window.dispatchEvent(pointer("pointerup", 80, 80));

    expect(pushed).toEqual([]);
  });
});
