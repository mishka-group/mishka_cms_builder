// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks, { PB_KIND_SHORTCUTS, clipKey, keptClip, lineStart, viewOf } from "../js/hooks.js";

// THE KEYS AN EDITOR KIND ADDS (a workflow, not a page): ⌘A, ⌘F and `?`. The page editor does not
// hear them, so its ⌘F stays the browser's find; a text field keeps each of them.
const live = [];

function chrome({ kind = "test.stage", inner = "" } = {}) {
  document.body.innerHTML = `<div id="pb-root" ${kind ? `data-kind="${kind}"` : ""}>${inner}</div>`;
  const ctx = {
    el: document.getElementById("pb-root"),
    pushEvent: vi.fn(),
    handleEvent: vi.fn(),
  };
  hooks.PbShortcuts.mounted.call(ctx);
  live.push([hooks.PbShortcuts, ctx]);
  return ctx;
}

function key(target, init) {
  const event = new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...init });
  target.dispatchEvent(event);
  return event;
}

afterEach(() => {
  while (live.length) {
    const [hook, ctx] = live.pop();
    hook.destroyed.call(ctx);
  }
  document.body.innerHTML = "";
});

describe("the keys of an editor kind", () => {
  it("names ⌘A, ⌘F and ? by the physical key", () => {
    expect(PB_KIND_SHORTCUTS({ metaKey: true, key: "ش", code: "KeyA" })).toBe("select_all");
    expect(PB_KIND_SHORTCUTS({ ctrlKey: true, key: "f", code: "KeyF" })).toBe("find");
    expect(PB_KIND_SHORTCUTS({ shiftKey: true, key: "?", code: "Slash" })).toBe("help");
    expect(PB_KIND_SHORTCUTS({ shiftKey: true, key: "/", code: "Slash" })).toBe("help");
    expect(PB_KIND_SHORTCUTS({ key: "/", code: "Slash" })).toBe(null);
    expect(PB_KIND_SHORTCUTS({ metaKey: true, shiftKey: true, key: "a", code: "KeyA" })).toBe(null);
  });

  it("⌘A on the canvas pushes select_all once", () => {
    const ctx = chrome();

    const event = key(document.body, { metaKey: true, key: "a", code: "KeyA" });

    expect(ctx.pushEvent).toHaveBeenCalledTimes(1);
    expect(ctx.pushEvent).toHaveBeenCalledWith("shortcut", { key: "select_all", node_id: null });
    expect(event.defaultPrevented).toBe(true);
  });

  it("? in a text field is typed, not sent", () => {
    const ctx = chrome({ inner: '<input id="name" type="text" />' });

    const event = key(document.getElementById("name"), { shiftKey: true, key: "?", code: "Slash" });

    expect(ctx.pushEvent).not.toHaveBeenCalled();
    expect(event.defaultPrevented).toBe(false);
  });

  it("the page editor keeps its ⌘F", () => {
    const ctx = chrome({ kind: null });

    const event = key(document.body, { metaKey: true, key: "f", code: "KeyF" });

    expect(ctx.pushEvent).not.toHaveBeenCalled();
    expect(event.defaultPrevented).toBe(false);
  });
});

describe("the code guard", () => {
  function pane({ dirty }) {
    document.body.innerHTML = `
      <div id="pane" data-pane="kind-code" ${dirty ? 'data-dirty="true"' : ""}>
        <div id="editor"><textarea>one\ntwo\nthree</textarea></div>
      </div>
      <button id="outline" phx-click="set_view" phx-value-view="outline">Outline</button>
      <button id="cmd" phx-click="view_canvas">Canvas</button>
      <button id="other" phx-click="tidy">Tidy</button>`;
    const ctx = { el: document.getElementById("pane"), pushEvent: vi.fn() };
    hooks.PbCodeGuard.mounted.call(ctx);
    live.push([hooks.PbCodeGuard, ctx]);
    return ctx;
  }

  function click(id) {
    const event = new MouseEvent("click", { bubbles: true, cancelable: true, button: 0 });
    document.getElementById(id).dispatchEvent(event);
    return event;
  }

  it("stops a view switch away from unapplied code and asks the server", () => {
    const ctx = pane({ dirty: true });

    expect(click("outline").defaultPrevented).toBe(true);
    expect(ctx.pushEvent).toHaveBeenCalledWith("code_leave", { to: "outline" });

    click("cmd");
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("code_leave", { to: "canvas" });
  });

  it("lets everything through when the code is applied, and any other press always", () => {
    const ctx = pane({ dirty: false });

    expect(click("outline").defaultPrevented).toBe(false);
    pane({ dirty: true });
    expect(click("other").defaultPrevented).toBe(false);
    expect(ctx.pushEvent).not.toHaveBeenCalled();
  });

  it("Show it puts the plain textarea's cursor at the line", () => {
    pane({ dirty: false });
    const editor = document.getElementById("editor");

    editor.dispatchEvent(new CustomEvent("pb:code-line", { bubbles: true, detail: { line: 3 } }));

    expect(editor.querySelector("textarea").selectionStart).toBe(lineStart("one\ntwo\nthree", 3));
    expect(lineStart("one\ntwo\nthree", 3)).toBe(8);
  });

  // A MutationObserver answers in a microtask of its own, so the mark is heard once one is over.
  const heard = () => new Promise((done) => queueMicrotask(done));

  it("tells the server when something is typed in the Code view, and when it is not any more", async () => {
    const ctx = pane({ dirty: false });
    expect(ctx.pushEvent).not.toHaveBeenCalled();

    ctx.el.setAttribute("data-dirty", "true");
    await heard();
    expect(ctx.pushEvent.mock.calls).toEqual([["code_typed", { typed: true }]]);

    ctx.el.setAttribute("data-dirty", "true");
    await heard();
    expect(ctx.pushEvent).toHaveBeenCalledTimes(1);

    hooks.PbCodeGuard.reconnected.call(ctx);
    expect(ctx.pushEvent).toHaveBeenCalledTimes(2);

    ctx.el.removeAttribute("data-dirty");
    await heard();
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("code_typed", { typed: false });
  });

  it("reads the view a press names", () => {
    document.body.innerHTML = '<button id="b" phx-click="set_view" phx-value-value="code">x</button>';
    expect(viewOf(document.getElementById("b"))).toBe("code");
    expect(viewOf(document.body)).toBe(null);
  });
});

describe("a file the server hands over", () => {
  it("pb:download saves the text under the name it gives", () => {
    const ctx = chrome();
    const [, save] = ctx.handleEvent.mock.calls.find(([name]) => name === "pb:download");
    URL.createObjectURL = vi.fn(() => "blob:code");
    URL.revokeObjectURL = vi.fn();
    const clicked = vi.spyOn(HTMLAnchorElement.prototype, "click").mockImplementation(() => {});

    save({ name: "flow.json", text: "{}", type: "application/json" });

    expect(clicked).toHaveBeenCalledTimes(1);
    expect(clicked.mock.instances[0].download).toBe("flow.json");
    expect(URL.createObjectURL.mock.calls[0][0].type).toBe("application/json");
    expect(document.querySelector("a[download]")).toBe(null);
    clicked.mockRestore();
  });
});

describe("the Undo and Redo buttons", () => {
  it("push one step per press, even while an answer is awaited", () => {
    const ctx = chrome({ inner: '<button id="redo"></button>' });
    const press = () =>
      document
        .getElementById("redo")
        .dispatchEvent(new CustomEvent("pb:step", { bubbles: true, detail: { step: "redo" } }));

    press();
    press();

    expect(ctx.pushEvent).toHaveBeenCalledTimes(2);
    expect(ctx.pushEvent).toHaveBeenNthCalledWith(2, "shortcut", { key: "redo" });
  });

  it("ignores a step it does not know", () => {
    const ctx = chrome();

    ctx.el.dispatchEvent(new CustomEvent("pb:step", { detail: { step: "drop" } }));

    expect(ctx.pushEvent).not.toHaveBeenCalled();
  });
});

describe("the copy kept for the tab", () => {
  afterEach(() => window.sessionStorage.clear());

  it("keeps the server's signed copy, hands it back on mount from its own element and with ⌘V", () => {
    window.sessionStorage.setItem(clipKey("test.stage"), "signed-1");
    const ctx = chrome();
    const clip = {
      el: Object.assign(document.createElement("span"), { id: "pb-kind-clip" }),
      pushEvent: vi.fn(),
      handleEvent: vi.fn(),
    };
    clip.el.dataset.kind = "test.stage";
    hooks.PbClip.mounted.call(clip);

    expect(ctx.pushEvent).not.toHaveBeenCalledWith("clip_restore", expect.anything());
    expect(clip.pushEvent).toHaveBeenCalledWith("clip_restore", { token: "signed-1" });

    const [, onClip] = clip.handleEvent.mock.calls.find(([name]) => name === "pb:clip");
    onClip({ token: "signed-2" });
    expect(keptClip("test.stage")).toBe("signed-2");

    key(document.body, { metaKey: true, key: "v", code: "KeyV" });
    expect(ctx.pushEvent).toHaveBeenLastCalledWith("shortcut", {
      key: "paste",
      node_id: null,
      clip_token: "signed-2",
    });
  });

  it("sends nothing extra when nothing was copied", () => {
    const ctx = chrome();

    key(document.body, { metaKey: true, key: "v", code: "KeyV" });
    expect(ctx.pushEvent).toHaveBeenCalledTimes(1);
    expect(ctx.pushEvent).toHaveBeenCalledWith("shortcut", { key: "paste", node_id: null });
  });
});
