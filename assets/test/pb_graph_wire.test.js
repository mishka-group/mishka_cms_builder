// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it } from "vitest";
import hooks from "../js/index.js";

// Three cards in a row with a focusable port on the first, a line from the first to the second
// with its hit path and, chosen, its two end handles.
function markup({ editable = true } = {}) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="${editable}"
      data-note-wire-start="Drawing a line."
      data-note-wire-to="To {name}, {number} of {count}."
      data-note-wire-none="Nothing takes it."
      data-note-wire-stopped="No line was drawn.">
      <p data-graph-note role="status" aria-live="polite"></p>
      <div data-graph-quick hidden></div>
      <div data-graph-menu hidden></div>
      <div id="viewport" data-graph-viewport>
        <div id="stage" data-graph-stage data-zoom="100" data-w="1400" data-h="600">
          <svg>
            <path id="pipe" data-edge="p1" data-from="a" data-to="b"
              data-points="262,30 300,30" data-from-side="right" data-to-side="left"
              d="M262 30 H300"></path>
            <path id="hit" data-edge-hit="p1" role="button" tabindex="0" d="M262 30 H300"></path>
            <circle id="end-to" data-edge-end="to" data-edge-of="p1" tabindex="0" cx="300" cy="30"></circle>
          </svg>
          <section id="a" data-card data-id="a" data-end="a" data-label="Start" data-x="0" data-y="0"
            style="left:0px; top:0px; width:262px; height:120px">
            <button data-grip>Start</button>
            <span id="port" data-port="right" data-port-of="a" data-port-y="22" role="button" tabindex="0"></span>
            <span id="stop" data-line-of="p1" role="button" tabindex="0"></span>
          </section>
          <section id="b" data-card data-id="b" data-end="b" data-label="Wait" data-x="300" data-y="0"
            style="left:300px; top:0px; width:262px; height:120px">
            <button data-grip>Wait</button>
          </section>
          <section id="c" data-card data-id="c" data-end="c" data-label="Ask" data-x="700" data-y="0"
            style="left:700px; top:0px; width:262px; height:120px">
            <button data-grip>Ask</button>
          </section>
        </div>
      </div>
    </div>`;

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
const press = (el, key) =>
  el.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }));
const said = () => document.querySelector("[data-graph-note]").textContent;

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  document.body.innerHTML = "";
});

describe("a line drawn with the keyboard", () => {
  const replies = { graph_connect_start: () => ({ targets: ["c", "b"] }) };

  it("Enter on a port lights the cards the server named, nearest first, and Enter joins it", async () => {
    const { pushed } = mount(markup(), replies);

    $("port").focus();
    press($("port"), "Enter");
    await settle();

    expect(named(pushed, "graph_connect_start")).toEqual([["graph_connect_start", { from: "a" }]]);
    expect($("b").dataset.connectOver).toBe("true");
    expect($("c").dataset.connect).toBe("target");
    expect(said()).toBe("Drawing a line. To Wait, 1 of 2.");

    press($("port"), "ArrowRight");
    expect($("c").dataset.connectOver).toBe("true");
    expect($("b").dataset.connectOver).toBeUndefined();
    expect(said()).toBe("To Ask, 2 of 2.");

    press($("port"), "ArrowRight");
    expect($("b").dataset.connectOver).toBe("true");

    press($("port"), "Enter");
    expect(named(pushed, "graph_connect")).toEqual([["graph_connect", { from: "a", to: "b" }]]);
    expect(document.querySelector("[data-connect-line]")).toBeNull();
    expect(document.activeElement).toBe($("port"));
  });

  it("the arrow keys choose a card while drawing and never move one", async () => {
    const { hook, pushed } = mount(markup(), replies);
    $("a").dataset.selected = "";

    press($("port"), "Enter");
    await settle();
    press($("port"), "ArrowDown");

    expect(hook.drag).toBeFalsy();
    expect(named(pushed, "graph_place")).toEqual([]);
  });

  it("Escape stops with nothing made and says so", async () => {
    const { pushed } = mount(markup(), replies);

    press($("port"), "Enter");
    await settle();
    press($("port"), "Escape");

    expect(named(pushed, "graph_connect")).toEqual([]);
    expect(document.querySelector("[data-connect]")).toBeNull();
    expect(said()).toBe("No line was drawn.");
  });

  it("says so when the kind takes the line nowhere", async () => {
    const { pushed } = mount(markup(), { graph_connect_start: () => ({ targets: [] }) });

    press($("port"), "Enter");
    await settle();
    press($("port"), "Enter");

    expect(said()).toBe("Nothing takes it.");
    expect(named(pushed, "graph_connect")).toEqual([]);
  });

  it("a watcher's port starts nothing", async () => {
    const { pushed } = mount(markup({ editable: false }), replies);

    press($("port"), "Enter");
    await settle();

    expect(named(pushed, "graph_connect_start")).toEqual([]);
  });
});

describe("a line chosen and carried with the keyboard", () => {
  it("Enter on the line chooses it, as a press does", () => {
    const { pushed } = mount(markup());

    press($("hit"), "Enter");

    expect(named(pushed, "select")).toEqual([["select", { type: "edge", id: "p1" }]]);
  });

  it("Enter or Space on the line opens its menu with its first item focused; Escape gives the focus back", async () => {
    const replies = {
      graph_ctx_menu: () => ({ items: [{ key: "pipe_kind:failure", label: "Make it the failure path" }] }),
    };
    const { pushed } = mount(markup(), replies);
    $("hit").getBoundingClientRect = () => ({ left: 262, top: 26, width: 38, height: 8 });

    for (const key of ["Enter", " "]) {
      $("hit").focus();
      press($("hit"), key);
      await settle();

      const menu = document.querySelector("[data-graph-menu]");
      expect(menu.hidden).toBe(false);
      expect(document.activeElement.dataset.graphMenuItem).toBe("pipe_kind:failure");

      press(document.activeElement, "Escape");
      expect(menu.hidden).toBe(true);
      expect(document.activeElement).toBe($("hit"));
    }

    expect(named(pushed, "graph_ctx_menu")).toHaveLength(2);
  });

  it("a kind picked with Enter gives the focus back to the line, and Tab then moves on, adding nothing", async () => {
    const replies = {
      graph_ctx_menu: () => ({
        items: [{ key: "pipe_kind:failure", label: "Make it the failure path", choice: true }],
      }),
    };
    const { pushed } = mount(markup(), replies);
    $("hit").getBoundingClientRect = () => ({ left: 262, top: 26, width: 38, height: 8 });

    $("hit").focus();
    press($("hit"), "Enter");
    await settle();
    document.activeElement.click();

    expect(named(pushed, "ctx")).toHaveLength(1);
    expect(document.querySelector("[data-graph-menu]").hidden).toBe(true);
    expect(document.activeElement).toBe($("hit"));

    press($("hit"), "Escape");
    const tab = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true });
    $("hit").dispatchEvent(tab);
    expect(tab.defaultPrevented).toBe(false);
    expect(document.querySelector("[data-graph-quick]").hidden).toBe(true);
  });

  it("Tab from a card's title moves the focus on; with nothing focused it opens Add a step", () => {
    mount(markup());
    const tab = () => {
      const event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true });
      (document.activeElement || document.body).dispatchEvent(event);
      return event.defaultPrevented;
    };

    document.querySelector("#a [data-grip]").focus();
    expect(tab()).toBe(false);
    expect(document.querySelector("[data-graph-quick]").hidden).toBe(true);

    document.activeElement.blur();
    press(document.body, "Escape");
    expect(tab()).toBe(true);
    expect(document.querySelector("[data-graph-quick]").hidden).toBe(false);
  });

  it("Tab past the last control of the page goes on, and opens Add a step again after a press", () => {
    mount(markup());
    const quick = document.querySelector("[data-graph-quick]");
    const tab = () => {
      const event = new KeyboardEvent("keydown", { key: "Tab", bubbles: true, cancelable: true });
      (document.activeElement || document.body).dispatchEvent(event);
      return event.defaultPrevented;
    };

    document.querySelector("#a [data-grip]").focus();
    tab();
    document.activeElement.blur();
    expect(tab()).toBe(false);
    expect(quick.hidden).toBe(true);

    document.body.dispatchEvent(new MouseEvent("pointerdown", { bubbles: true }));
    expect(tab()).toBe(true);
    expect(quick.hidden).toBe(false);
  });

  it("Enter on a line's stop in its source card chooses the line and opens its menu; Escape gives the focus back to the stop", async () => {
    const replies = {
      graph_ctx_menu: () => ({ items: [{ key: "pipe_kind:failure", label: "Make it the failure path" }] }),
    };
    const { pushed } = mount(markup(), replies);
    $("hit").getBoundingClientRect = () => ({ left: 262, top: 26, width: 38, height: 8 });

    $("stop").focus();
    press($("stop"), "Enter");
    await settle();

    expect(named(pushed, "select")).toEqual([["select", { type: "edge", id: "p1" }]]);
    expect(named(pushed, "graph_ctx_menu")).toEqual([["graph_ctx_menu", { type: "edge", id: "p1" }]]);
    expect(document.activeElement.dataset.graphMenuItem).toBe("pipe_kind:failure");

    press(document.activeElement, "Escape");
    expect(document.activeElement).toBe($("stop"));
  });

  it("on a canvas only watched, Enter on the line chooses it and opens no menu", async () => {
    const { pushed } = mount(markup({ editable: false }));

    press($("hit"), "Enter");
    await settle();

    expect(named(pushed, "select")).toHaveLength(1);
    expect(named(pushed, "graph_ctx_menu")).toEqual([]);
  });

  it("Enter on an end carries it to the card chosen with the arrows", () => {
    const { pushed } = mount(markup());

    press($("end-to"), "Enter");
    expect($("b").dataset.connectOver).toBe("true");
    press($("end-to"), "ArrowRight");
    press($("end-to"), "Enter");

    expect(named(pushed, "graph_reconnect")).toEqual([
      ["graph_reconnect", { id: "p1", end: "to", to: "c" }],
    ]);
    expect($("pipe").style.opacity).toBe("");
  });

  it("Enter on the card it already joins changes nothing", () => {
    const { pushed } = mount(markup());

    press($("end-to"), "Enter");
    press($("end-to"), "Enter");

    expect(named(pushed, "graph_reconnect")).toEqual([]);
  });
});
