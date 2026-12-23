// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";

// A row of Layers under the mouse, or with the keyboard's focus, previews its part on the canvas:
// `data-hover-preview`, set and taken away in the browser alone.
const card = (id, parent, nodes) => `
  <section id="pb-graph-container-${id}" data-card data-id="${id}" ${parent ? `data-parent="${parent}"` : ""}>
    ${nodes.map((node) => `<button id="pb-graph-node-${node}" data-graph-node="${node}"></button>`).join("")}
  </section>`;

const row = (type, id, parent = "") => `
  <div id="row-${id}" data-tree-row="${id}" data-tree-type="${type}" data-tree-parent="${parent}" tabindex="-1">
    <button id="pick-${id}" tabindex="-1" data-tree-pick>${id}</button>
  </div>`;

function build() {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div data-graph-viewport>
        <div data-graph-stage data-zoom="100">
          <svg>
            <path id="pb-graph-edge-p1" data-edge="p1" data-from="fetch" data-to="checks"></path>
            <path id="pb-graph-edge-p2" data-edge="p2" data-from="work" data-to="gone"></path>
            <path id="trunk" data-trunk-of="p1 p9"></path>
            <path id="other-trunk" data-trunk-of="p11"></path>
          </svg>
          ${card("work", "", ["fetch", "save"])}
          ${card("checks", "", ["look"])}
          ${card("deep", "checks", ["count"])}
          ${card("deeper", "deep", [])}
        </div>
      </div>
    </div>
    <div data-graph-tree data-editable="true">
      <input id="filter" data-tree-filter />
      <div role="tree">
        ${row("container", "work")}${row("node", "fetch", "work")}${row("node", "save", "work")}
        ${row("container", "checks")}${row("edge", "p1", "fetch")}${row("edge", "p2", "work")}
      </div>
    </div>
    <p id="elsewhere"></p>`;
}

const el = (id) => document.getElementById(id);
const lit = () =>
  Array.from(document.querySelectorAll("[data-hover-preview]"), (one) =>
    one.id.replace("pb-graph-", ""),
  ).sort();

let frames;
let hook;
let pushed;

const frame = () => frames.splice(0).forEach((fn) => fn());

const point = (name, id, init = {}) => {
  const event = new Event(name, { bubbles: true });
  Object.assign(event, { pointerType: "mouse", relatedTarget: null, ...init });
  el(id).dispatchEvent(event);
};

const over = (id, init) => {
  point("pointerover", id, init);
  frame();
};

beforeEach(() => {
  frames = [];
  pushed = vi.fn(() => Promise.resolve({}));
  vi.stubGlobal("requestAnimationFrame", (fn) => frames.push(fn));
  vi.stubGlobal("cancelAnimationFrame", () => frames.splice(0));
  build();
  hook = Object.create(hooks.PbGraph);
  hook.el = el("pb-graph");
  hook.pushEvent = pushed;
  hook.handleEvent = () => {};
  hook.mounted();
  frame();
  pushed.mockClear();
});

afterEach(() => {
  hook.destroyed();
  vi.unstubAllGlobals();
  document.body.innerHTML = "";
});

describe("a row of Layers under the mouse", () => {
  it("lights its step, its group with all inside it, or its pipe with both ends", () => {
    over("pick-fetch");
    expect(lit()).toEqual(["node-fetch"]);

    over("row-checks");
    expect(lit()).toEqual(["container-checks", "container-deep", "container-deeper"]);

    over("pick-p1");
    expect(lit()).toEqual([
      "container-checks",
      "container-deep",
      "container-deeper",
      "edge-p1",
      "node-fetch",
      "trunk",
    ]);

    // An end that is not drawn leaves the rest lit.
    over("pick-p2");
    expect(lit()).toEqual(["container-work", "edge-p2"]);

    over("elsewhere");
    expect(lit()).toEqual([]);
    expect(pushed).not.toHaveBeenCalled();
  });

  it("never touches what is chosen", () => {
    el("pb-graph-node-fetch").setAttribute("data-selected", "");
    hook.toggleChosen("save");
    const before = el("pb-graph").innerHTML;

    over("pick-fetch");
    expect(lit()).toEqual(["node-fetch"]);
    over("row-work");
    over("elsewhere");

    expect(el("pb-graph").innerHTML).toBe(before);
    expect(pushed).not.toHaveBeenCalled();
  });

  it("goes when the pointer leaves the page, and when the window loses it", () => {
    over("pick-fetch");
    point("pointerout", "pick-fetch");
    frame();
    expect(lit()).toEqual([]);

    over("pick-fetch");
    window.dispatchEvent(new Event("blur"));
    frame();
    expect(lit()).toEqual([]);
  });

  it("draws only the last of many rows crossed in one frame", () => {
    const paint = vi.spyOn(hook, "hoverPaint");
    for (const id of ["row-work", "pick-fetch", "pick-save", "pick-p1", "pick-save"])
      point("pointerover", id);
    expect(lit()).toEqual([]);
    frame();
    expect(paint).toHaveBeenCalledTimes(1);
    expect(lit()).toEqual(["node-save"]);
  });

  it("shows nothing for a finger", () => {
    over("pick-fetch", { pointerType: "touch" });
    expect(lit()).toEqual([]);
  });

  it("shows nothing while a row or a card is carried", () => {
    over("pick-fetch");
    hook.treeDown({ target: el("pick-fetch"), button: 0, clientX: 0, clientY: 0 });
    hook.treeMove({ clientX: 0, clientY: 40, preventDefault: () => {} });
    expect(lit()).toEqual([]);
    over("pick-save");
    expect(lit()).toEqual([]);

    // Let go: the row the pointer is on now shows.
    hook.endTree();
    frame();
    expect(lit()).toEqual(["node-save"]);

    hook.piece = {};
    over("row-work");
    expect(lit()).toEqual([]);
    hook.piece = null;
  });

  it("is drawn again after a patch, and gone with its row", () => {
    over("pick-fetch");
    el("pb-graph-node-fetch").removeAttribute("data-hover-preview");
    document.dispatchEvent(new Event("phx:update"));
    expect(lit()).toEqual(["node-fetch"]);

    // The part is drawn anew by the patch.
    const work = el("pb-graph-container-work");
    work.innerHTML = '<button id="pb-graph-node-fetch" data-graph-node="fetch"></button>';
    document.dispatchEvent(new Event("phx:update"));
    expect(lit()).toEqual(["node-fetch"]);

    el("row-fetch").remove();
    document.dispatchEvent(new Event("phx:update"));
    expect(lit()).toEqual([]);
  });

  it("leaves nothing behind when the canvas goes", () => {
    over("pick-fetch");
    hook.destroyed();
    expect(lit()).toEqual([]);
    over("pick-save");
    expect(lit()).toEqual([]);
  });
});

describe("a row of Layers with the keyboard's focus", () => {
  // jsdom does not tell a key's focus from a press's.
  const focus = (id, visible) => {
    const matches = Element.prototype.matches;
    vi.spyOn(el(id), "matches").mockImplementation(function (selector) {
      return selector === ":focus-visible" ? visible : matches.call(this, selector);
    });
    el(id).focus();
    frame();
  };

  it("previews as the mouse does, until the focus leaves", () => {
    focus("row-fetch", true);
    expect(lit()).toEqual(["node-fetch"]);

    // The mouse goes first; away again, the focused row shows.
    over("row-work");
    expect(lit()).toEqual(["container-work"]);
    over("elsewhere");
    expect(lit()).toEqual(["node-fetch"]);

    el("filter").focus();
    frame();
    expect(lit()).toEqual([]);
  });

  it("Escape lets go of the row and the preview", () => {
    focus("row-fetch", true);
    el("row-fetch").dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }));
    frame();
    expect(lit()).toEqual([]);
  });

  it("does not keep the preview of a row a mouse press put the focus on", () => {
    over("pick-fetch");
    focus("pick-fetch", false);
    over("elsewhere");
    expect(lit()).toEqual([]);
  });
});

it("a tree of 200 rows is crossed without a request or a layout read", () => {
  const tree = document.querySelector("[role=tree]");
  tree.insertAdjacentHTML(
    "beforeend",
    Array.from({ length: 200 }, (_, n) => row("node", `s${n}`, "work")).join(""),
  );
  const measured = vi.spyOn(Element.prototype, "getBoundingClientRect");
  for (let n = 0; n < 200; n++) over(`pick-s${n}`);
  over("pick-save");
  expect(lit()).toEqual(["node-save"]);
  expect(measured).not.toHaveBeenCalled();
  expect(pushed).not.toHaveBeenCalled();
});
