// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it } from "vitest";
import hooks from "../js/index.js";
import { fitZoom, landed } from "../js/pb_graph.js";

// The graph canvas as `GraphCanvas` draws it: a stage with one card, one pipe joined to it, and its
// label, at the zoom the server holds.
function markup(zoom = 100) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div data-graph-viewport style="width:600px;height:400px;overflow:auto">
        <div data-graph-stage data-zoom="${zoom}" data-w="1200" data-h="800" data-min="60"
          data-max="130" data-step="10">
          <svg><path id="pipe" data-from="work" data-to="done"></path>
            <path id="other" data-from="a" data-to="b"></path></svg>
          <button id="label" data-from="work" data-to="done"></button>
          <section id="card" data-card data-id="work" data-x="100" data-y="40">
            <button id="grip" data-grip>Work</button>
          </section>
        </div>
      </div>
    </div>`;
  return document.getElementById("pb-graph");
}

function mount(el) {
  const pushed = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = el;
  hook.pushEvent = (event, payload) => pushed.push([event, payload]);
  hook.handleEvent = () => {};
  hook.mounted();
  return { hook, pushed };
}

const pointer = (type, x, y) =>
  new PointerEvent(type, { bubbles: true, button: 0, clientX: x, clientY: y });

afterEach(() => {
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
  it("is the start plus the pointer's travel in stage pixels, never past the edge", () => {
    expect(landed({ x: 100, y: 40, dx: 60, dy: 30, zoom: 0.5 })).toEqual({ x: 220, y: 100 });
    expect(landed({ x: 20, y: 20, dx: -200, dy: -200, zoom: 1 })).toEqual({ x: 8, y: 8 });
  });
});

describe("PbGraph's container drag", () => {
  it("follows the pointer with a transform, dims the joined pipes, and pushes once on release", () => {
    const { pushed } = mount(markup(50));
    const grip = document.getElementById("grip");
    const card = document.getElementById("card");

    grip.dispatchEvent(pointer("pointerdown", 10, 10));
    window.dispatchEvent(pointer("pointermove", 40, 30));
    window.dispatchEvent(pointer("pointermove", 70, 40));

    expect(card.style.transform).toBe("translate(120px, 60px)");
    expect(document.getElementById("pipe").hasAttribute("data-dimmed")).toBe(true);
    expect(document.getElementById("label").hasAttribute("data-dimmed")).toBe(true);
    expect(document.getElementById("other").hasAttribute("data-dimmed")).toBe(false);
    expect(pushed).toEqual([]);

    window.dispatchEvent(pointer("pointerup", 70, 40));

    expect(pushed).toEqual([["graph_place", { id: "work", x: 220, y: 100 }]]);
    expect(card.style.transform).toBe("");
    expect(card.style.left).toBe("220px");
    expect(document.getElementById("pipe").hasAttribute("data-dimmed")).toBe(false);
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
