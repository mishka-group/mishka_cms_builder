// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { describe, expect, it } from "vitest";
import hooks from "../js/index.js";

// The view note under the canvas and the single frame it speaks of, `drawn` pixels wide.
function mount({ drawn, width = 1180, zoom = 1 }) {
  document.body.innerHTML = `
    <div data-role="pb-single-frame" style="--pb-single-zoom:${zoom}"></div>
    <span id="pb-viewscale" data-width="${width}">${Math.round(zoom * 100)}%</span>
  `;
  Object.defineProperty(document.querySelector('[data-role="pb-single-frame"]'), "clientWidth", {
    value: drawn,
  });
  const hook = Object.create(hooks.PbScale);
  hook.el = document.getElementById("pb-viewscale");
  hook.mounted();
  return hook.el;
}

describe("PbScale", () => {
  it("says how large a desktop shrunk to a phone's width is drawn", () => {
    expect(mount({ drawn: 354 }).textContent).toBe("30%");
  });

  it("says the zoom when the device fits the column", () => {
    expect(mount({ drawn: 1400 }).textContent).toBe("100%");
    expect(mount({ drawn: 375, width: 375, zoom: 1 }).textContent).toBe("100%");
    expect(mount({ drawn: 708, zoom: 0.6 }).textContent).toBe("60%");
  });

  it("keeps the server's number while nothing is laid out", () => {
    expect(mount({ drawn: 0, zoom: 0.8 }).textContent).toBe("80%");
  });
});
