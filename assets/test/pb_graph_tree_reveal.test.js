// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";

// The Layers list of a graph kind, beside the canvas: a part chosen on the canvas has its row
// brought into view (`pb:graph-tree-reveal`), as the page editor's Layers do. jsdom has no layout,
// so every box is stated.
function build() {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true">
      <div data-graph-viewport><div data-graph-stage data-zoom="100"></div></div>
    </div>
    <div data-graph-tree data-editable="true">
      <div id="list" role="tree">
        <div id="near" data-tree-row="near" data-tree-type="node"></div>
        <div id="far" data-tree-row="far" data-tree-type="node"></div>
      </div>
    </div>`;

  const list = document.getElementById("list");
  Object.defineProperty(list, "clientHeight", { value: 400 });
  list.getBoundingClientRect = () => ({ top: 100, bottom: 500, height: 400 });
  list.scrollTo = vi.fn(({ top }) => (list.scrollTop = top));
  const at = (id, top) =>
    (document.getElementById(id).getBoundingClientRect = () => ({
      top,
      bottom: top + 30,
      height: 30,
    }));
  at("near", 120);
  at("far", 900);
  return list;
}

const live = [];

function mount() {
  const handlers = {};
  const hook = Object.create(hooks.PbGraph);
  hook.el = document.getElementById("pb-graph");
  hook.pushEvent = () => Promise.resolve({});
  hook.handleEvent = (name, fn) => (handlers[name] = fn);
  hook.mounted();
  live.push(hook);
  return handlers;
}

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  vi.unstubAllGlobals();
  document.body.innerHTML = "";
});

describe("a part chosen on the canvas, in Layers", () => {
  it("scrolls its row to the middle of the list when it is out of view, and leaves one in view", () => {
    vi.stubGlobal("requestAnimationFrame", (fn) => fn());
    const list = build();
    const handlers = mount();

    handlers["pb:graph-tree-reveal"]({ id: "near" });
    expect(list.scrollTo).not.toHaveBeenCalled();

    handlers["pb:graph-tree-reveal"]({ id: "far" });
    expect(list.scrollTo).toHaveBeenCalledWith({ top: 800 - 185 });
  });
});
