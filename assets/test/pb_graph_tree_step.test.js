// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it } from "vitest";
import hooks from "../js/index.js";

const row = (id, type, parent = "", more = "") =>
  `<div tabindex="-1" data-tree-row="${id}" data-tree-type="${type}" data-tree-parent="${parent}" ${more}></div>`;

const live = [];

function mount({ editable = "true", filter = "" } = {}) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="${editable}" data-note-tree-fixed="It stays there.">
      <div data-graph-viewport><div data-graph-stage data-zoom="100"></div></div>
    </div>
    <div data-graph-tree data-editable="${editable}">
      <input data-tree-filter value="${filter}" />
      <div role="tree">
        ${row("start", "container")}
        ${row("trigger", "node", "start", 'data-tree-fixed="true"')}
        ${row("work", "container")}
        ${row("fetch", "node", "work")}
        ${row("save", "node", "work")}
        ${row("p1", "edge", "work")}
        ${row("done", "container")}
        ${row("end", "node", "done")}
      </div>
    </div>`;

  const sent = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = document.getElementById("pb-graph");
  hook.pushEvent = (name, params) => {
    sent.push([name, params]);
    return Promise.resolve({});
  };
  hook.handleEvent = () => {};
  hook.mounted();
  live.push(hook);
  return sent;
}

function press(id, key, more = {}) {
  const target = document.querySelector(`[data-tree-row="${id}"]`);
  target.focus();
  target.dispatchEvent(
    new KeyboardEvent("keydown", { key, altKey: true, bubbles: true, cancelable: true, ...more }),
  );
  return target;
}

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  document.body.innerHTML = "";
});

const moves = (sent) => sent.filter(([name]) => name === "tree_drop").map(([, params]) => params);

describe("Alt with an arrow on a step's row in Layers", () => {
  it("moves the step one place in its group, and keeps the focus on it", async () => {
    const sent = mount();
    press("save", "ArrowUp");
    const target = press("fetch", "ArrowDown");

    expect(moves(sent)).toEqual([
      { type: "node", id: "save", parent: "work", index: 0 },
      { type: "node", id: "fetch", parent: "work", index: 1 },
    ]);

    target.blur();
    await Promise.resolve();
    await Promise.resolve();
    expect(document.activeElement).toBe(target);
  });

  it("takes it to the end of the group before, or the start of the one after", () => {
    const sent = mount();
    press("fetch", "ArrowUp");
    press("save", "ArrowDown");
    press("end", "ArrowDown");

    expect(moves(sent)).toEqual([
      { type: "node", id: "fetch", parent: "start", index: null },
      { type: "node", id: "save", parent: "done", index: 0 },
    ]);
  });

  it("moves no row the kind keeps in place, no group, none of a page that watches or filters", () => {
    const sent = mount();
    press("trigger", "ArrowDown");
    press("work", "ArrowDown");
    expect(sent.map(([name]) => name)).toEqual(["tree_fixed"]);

    const watched = mount({ editable: "false" });
    press("save", "ArrowUp");
    expect(moves(watched)).toEqual([]);

    const filtered = mount({ filter: "sa" });
    press("save", "ArrowUp");
    expect(moves(filtered)).toEqual([]);
  });

  it("leaves the arrows alone without Alt", () => {
    const sent = mount();
    press("save", "ArrowUp", { altKey: false });
    expect(moves(sent)).toEqual([]);
    expect(document.activeElement.dataset.treeRow).toBe("fetch");
  });
});
