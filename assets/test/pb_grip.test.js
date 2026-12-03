// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks, { panesKey, readPanes } from "../js/hooks.js";

const live = [];

function grip({ side = "right", target = "rail" } = {}) {
  document.body.innerHTML = `
    <div id="grip" data-panel="kind-rail" data-min="260" data-max="560" data-var="--rail-w"
         data-target="${target}" data-side="${side}" tabindex="0"></div>
    <aside id="rail"></aside>`;
  Object.defineProperty(document.getElementById("rail"), "offsetWidth", { value: 320 });

  const ctx = { el: document.getElementById("grip"), pushEvent: vi.fn() };
  ctx.el.setPointerCapture = vi.fn();
  for (const [name, fn] of Object.entries(hooks.PbGrip)) {
    if (typeof fn === "function" && name !== "mounted" && name !== "destroyed") ctx[name] = fn;
  }
  hooks.PbGrip.mounted.call(ctx);
  live.push(ctx);
  return ctx;
}

const pointer = (el, type, clientX) =>
  el.dispatchEvent(Object.assign(new Event(type, { bubbles: true }), { clientX, clientY: 0, pointerId: 1 }));

const press = (el, key, init = {}) => {
  el.dispatchEvent(new KeyboardEvent("keydown", { key, bubbles: true, cancelable: true, ...init }));
  el.dispatchEvent(new KeyboardEvent("keyup", { key, bubbles: true }));
};

afterEach(() => {
  while (live.length) hooks.PbGrip.destroyed.call(live.pop());
  document.documentElement.style.removeProperty("--rail-w");
  window.sessionStorage.clear();
  document.body.innerHTML = "";
});

describe("the rail's grip", () => {
  it("widens a right rail when dragged to the left, and tells the server once", () => {
    const ctx = grip();

    pointer(ctx.el, "pointerdown", 1000);
    pointer(ctx.el, "pointermove", 900);
    pointer(ctx.el, "pointerup", 900);

    expect(ctx.pushEvent).toHaveBeenCalledTimes(1);
    expect(ctx.pushEvent).toHaveBeenCalledWith("resize", { panel: "kind-rail", value: 420 });
    expect(document.documentElement.style.getPropertyValue("--rail-w")).toBe("420px");
  });

  it("stops at its bounds", () => {
    const ctx = grip();

    pointer(ctx.el, "pointerdown", 1000);
    pointer(ctx.el, "pointermove", 100);
    pointer(ctx.el, "pointerup", 100);

    expect(ctx.pushEvent).toHaveBeenCalledWith("resize", { panel: "kind-rail", value: 560 });
  });

  it("moves with the arrow keys, Shift for bigger steps, Home and End to the ends", () => {
    const ctx = grip();

    press(ctx.el, "ArrowLeft");
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("resize", { panel: "kind-rail", value: 336 });

    press(ctx.el, "ArrowRight", { shiftKey: true });
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("resize", { panel: "kind-rail", value: 260 });

    press(ctx.el, "End");
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("resize", { panel: "kind-rail", value: 560 });

    press(ctx.el, "a");
    expect(ctx.pushEvent).toHaveBeenCalledTimes(3);
  });
});

describe("the panes kept for the tab", () => {
  it("hands the kept panes back once after a reload, and keeps each answer", () => {
    window.sessionStorage.setItem(panesKey("test.kind"), JSON.stringify({ rail_width: 410 }));
    document.body.innerHTML = `<div id="body" data-keep="test.kind"></div>`;
    const handlers = {};
    const ctx = {
      el: document.getElementById("body"),
      pushEvent: vi.fn(),
      handleEvent: (name, fn) => (handlers[name] = fn),
    };

    hooks.PbPanes.mounted.call(ctx);
    expect(ctx.pushEvent).toHaveBeenCalledWith("panes", { rail_width: 410 });

    handlers["pb:panes"]({ rail_width: 300, rail_hidden: true });
    expect(readPanes(window.sessionStorage, "test.kind")).toEqual({ rail_width: 300, rail_hidden: true });
  });

  it("reads nothing from a broken entry", () => {
    window.sessionStorage.setItem(panesKey("x"), "{not json");
    expect(readPanes(window.sessionStorage, "x")).toBe(null);
  });
});

describe("a tab strip's fit", () => {
  function strip(widths) {
    document.body.innerHTML = `<div id="strip" data-fit="icons"></div>`;
    const el = document.getElementById("strip");
    Object.defineProperty(el, "clientWidth", { configurable: true, get: () => widths.box });
    Object.defineProperty(el, "scrollWidth", {
      configurable: true,
      get: () => (el.dataset.fit === "labels" ? widths.labels : widths.icons),
    });
    return el;
  }

  it("keeps the labels when they fit its own box, whatever the server guessed", () => {
    const el = strip({ box: 300, labels: 280, icons: 120 });
    const ctx = { el };

    hooks.PbFit.mounted.call(ctx);
    expect(el.dataset.fit).toBe("labels");
    hooks.PbFit.destroyed.call(ctx);
  });

  it("shows icons when the labels overflow, and labels again after the box grows", () => {
    const widths = { box: 200, labels: 280, icons: 120 };
    const el = strip(widths);
    const ctx = { el };

    hooks.PbFit.mounted.call(ctx);
    expect(el.dataset.fit).toBe("icons");

    widths.box = 320;
    el.dataset.fit = "icons";
    hooks.PbFit.updated.call(ctx);
    expect(el.dataset.fit).toBe("labels");
    hooks.PbFit.destroyed.call(ctx);
  });
});

describe("a field's count", () => {
  it("counts the letters of the named field as they are typed, and marks the end", () => {
    document.body.innerHTML = `
      <form id="f"><input name="form[name]" /><input name="form[other]" /></form>
      <p id="count" data-for="f" data-field="name" data-max="5">0 / 5</p>`;
    const ctx = { el: document.getElementById("count") };
    ctx.show = hooks.PbCount.show;
    hooks.PbCount.mounted.call(ctx);

    const name = document.querySelector('[name="form[name]"]');
    name.value = "Café";
    name.dispatchEvent(new Event("input", { bubbles: true }));
    expect(ctx.el.textContent).toBe("4 / 5");

    const other = document.querySelector('[name="form[other]"]');
    other.value = "ignored text";
    other.dispatchEvent(new Event("input", { bubbles: true }));
    expect(ctx.el.textContent).toBe("4 / 5");

    name.value = "Cafés";
    name.dispatchEvent(new Event("input", { bubbles: true }));
    expect(ctx.el.hasAttribute("data-full")).toBe(true);

    hooks.PbCount.destroyed.call(ctx);
  });
});
