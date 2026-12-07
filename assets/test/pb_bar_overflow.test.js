// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { beforeEach, describe, expect, it } from "vitest";
import { overflowBar } from "../js/hooks.js";

// The markup `Shell.top_bar/1` draws: buttons with a priority, and the ••• menu holding an entry for
// each that may leave. jsdom lays nothing out, so the row's width is the sum of the buttons still in
// it, 100px each, against `room`.
function bar({ room, identity = 400 }) {
  document.body.innerHTML = `
    <header id="pb-topbar" data-overflow data-identity-min="180">
      <div data-role="pb-identity"></div>
      <div data-role="pb-more" data-overflow-more hidden>
        <button data-overflow-for="b-review" hidden></button>
        <button data-overflow-for="b-history" hidden></button>
        <button data-overflow-for="b-reload" hidden></button>
      </div>
      <button id="b-reload" data-priority="3"></button>
      <button id="b-review" data-priority="2"></button>
      <button id="b-history" data-priority="3"></button>
      <button id="b-publish"></button>
      <button id="b-lonely" data-priority="3"></button>
    </header>`;

  const el = document.getElementById("pb-topbar");
  const shown = () => el.querySelectorAll("button[id]:not([data-overflowed])").length;
  Object.defineProperty(el, "scrollWidth", { get: () => shown() * 100 });
  Object.defineProperty(el, "clientWidth", { get: () => room, configurable: true });
  Object.defineProperty(el.querySelector("[data-role='pb-identity']"), "clientWidth", {
    get: () => identity,
  });
  return el;
}

const entry = (el, id) => el.querySelector(`[data-overflow-for="${id}"]`);

describe("overflowBar", () => {
  beforeEach(() => {
    document.body.innerHTML = "";
  });

  it("leaves the row alone when it fits", () => {
    const el = bar({ room: 500 });

    expect(overflowBar(el)).toEqual([]);
    expect(el.querySelector("[data-overflowed]")).toBe(null);
    expect(el.querySelector("[data-overflow-more]").hidden).toBe(true);
  });

  it("moves priority 3 first, the rightmost first, and shows each one's entry", () => {
    const el = bar({ room: 380 });

    expect(overflowBar(el)).toEqual(["b-history", "b-reload"]);
    expect(entry(el, "b-history").hidden).toBe(false);
    expect(entry(el, "b-reload").hidden).toBe(false);
    expect(entry(el, "b-review").hidden).toBe(true);
    expect(el.querySelector("[data-overflow-more]").hidden).toBe(false);
  });

  it("then priority 2, and never a button of priority 1 or one the menu has no entry for", () => {
    const el = bar({ room: 100 });

    expect(overflowBar(el)).toEqual(["b-history", "b-reload", "b-review"]);
    expect(el.querySelector("#b-publish").hasAttribute("data-overflowed")).toBe(false);
    expect(el.querySelector("#b-lonely").hasAttribute("data-overflowed")).toBe(false);
  });

  it("brings them back once the bar is wide again", () => {
    const el = bar({ room: 100 });
    overflowBar(el);

    Object.defineProperty(el, "clientWidth", { get: () => 900 });

    expect(overflowBar(el)).toEqual([]);
    expect(el.querySelector("[data-overflowed]")).toBe(null);
    expect(entry(el, "b-reload").hidden).toBe(true);
  });

  it("counts a title block squeezed under its floor as not fitting", () => {
    const el = bar({ room: 900, identity: 120 });

    expect(overflowBar(el)).toEqual(["b-history", "b-reload", "b-review"]);
  });
});
