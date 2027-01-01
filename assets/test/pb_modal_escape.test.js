// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { afterEach, beforeEach, describe, expect, it } from "vitest";
import hooks from "../js/index.js";

// ESCAPE IN AN OPEN MODAL HAS ONE OWNER, AND IT IS THE MODAL.
//
// The Code window, Find, the reload and leave questions, Examples, Settings and the new-folder form
// each close on their own `phx-window-keydown`. The keyboard hook on `#pb-root` pushed `shortcut`
// escape for the same press, and its push locks `#pb-root`: LiveView then patched the modal's
// removal into a detached copy of the locked tree. The dialog faded, its full-screen backdrop
// stayed, and every click in the editor landed on it until a reload. The server half, that each of
// those modals carries the mark, is `keyboard_test.exs`.
const live = [];

function chrome(modal = "", kind = null) {
  document.body.innerHTML = `<div id="pb-root" data-selection="h1">${modal}</div>`;
  if (kind) document.getElementById("pb-root").dataset.kind = kind;

  const ctx = {
    el: document.getElementById("pb-root"),
    pushed: [],
    pushEvent(name, payload) {
      this.pushed.push([name, payload]);
    },
    handleEvent: () => {},
  };

  hooks.PbShortcuts.mounted.call(ctx);
  live.push(ctx);
  return ctx;
}

function key(init, target = document.body) {
  const event = new KeyboardEvent("keydown", { bubbles: true, cancelable: true, ...init });
  target.dispatchEvent(event);
  return event;
}

const escape = (target) => key({ key: "Escape", code: "Escape" }, target);

const SOURCE_MODAL =
  '<div id="pb-source-modal" phx-window-keydown="close_source" phx-key="escape" data-pb-modal>' +
  '<section><button id="pb-source-close" type="button">x</button></section></div>';

beforeEach(() => {
  document.body.innerHTML = "";
});

afterEach(() => {
  while (live.length) {
    const ctx = live.pop();
    if (ctx.done) ctx.done();
    else hooks.PbShortcuts.destroyed.call(ctx);
  }
});

// A box that asks something inside a window, such as a sheet's tab asking why, is closed by Escape
// as its Cancel closes it; the window under it stays and never hears the press.
describe("escape while a box of a window asks something", () => {
  const SHEET =
    '<div id="pb-kind-sheet" data-pb-modal><div id="box">' +
    '<textarea id="note"></textarea><button id="cancel" data-pb-cancel>Cancel</button></div></div>';

  function open(after = "") {
    const ctx = chrome(SHEET + after, "automation.workflow");
    const heard = [];
    const windows = (event) => heard.push(event.key);
    window.addEventListener("keydown", windows);
    live.push({ el: ctx.el, done: () => window.removeEventListener("keydown", windows) });
    document.getElementById("cancel").addEventListener("click", () => heard.push("cancel"));
    return heard;
  }

  it("presses the box's Cancel, and the window does not hear it", () => {
    const heard = open();

    escape(document.getElementById("note"));
    expect(heard).toEqual(["cancel"]);

    document.getElementById("box").remove();
    escape();
    expect(heard).toEqual(["cancel", "Escape"]);
  });

  it("is the question's while one is open over the window", () => {
    const heard = open('<div data-role="gervaz-question"></div>');

    escape(document.getElementById("note"));
    expect(heard).toEqual(["Escape"]);
  });
});

describe("escape while a modal is open", () => {
  it("is left to the modal: the hook pushes nothing and leaves the key alone", () => {
    const ctx = chrome(SOURCE_MODAL);

    const event = escape(document.getElementById("pb-source-close"));

    expect(ctx.pushed).toEqual([]);
    expect(event.defaultPrevented).toBe(false);
  });

  it("whatever has the focus outside the modal", () => {
    const ctx = chrome(SOURCE_MODAL);

    escape(document.body);
    escape(document.getElementById("pb-root"));

    expect(ctx.pushed).toEqual([]);
  });

  it("goes back to the editor once the modal has gone", () => {
    const ctx = chrome(SOURCE_MODAL);

    document.getElementById("pb-source-modal").remove();
    const event = escape();

    expect(ctx.pushed).toEqual([["shortcut", { key: "escape", node_id: "h1" }]]);
    expect(event.defaultPrevented).toBe(true);
  });
});

// THE CANVAS BEHIND A WINDOW IS OUT OF REACH. With the focus on a button of a window, Delete removed
// the step selected behind it and ⌘Z undid a change the window hid.
describe("the editor's other keys while a modal is open", () => {
  const CANVAS_KEYS = [
    { key: "Delete", code: "Delete" },
    { key: "Backspace", code: "Backspace" },
    { metaKey: true, key: "z", code: "KeyZ" },
    { metaKey: true, shiftKey: true, key: "z", code: "KeyZ" },
    { metaKey: true, key: "c", code: "KeyC" },
    { metaKey: true, key: "x", code: "KeyX" },
    { metaKey: true, key: "v", code: "KeyV" },
    { metaKey: true, key: "d", code: "KeyD" },
    { metaKey: true, key: "a", code: "KeyA" },
    { metaKey: true, key: "/", code: "Slash" },
    { shiftKey: true, key: "!", code: "Digit1" },
  ];

  it.each([null, "test.stage"])("stay with the window, and with the browser (kind %s)", (kind) => {
    const ctx = chrome(SOURCE_MODAL, kind);

    const events = CANVAS_KEYS.map((init) => key(init, document.getElementById("pb-source-close")));

    expect(ctx.pushed).toEqual([]);
    expect(events.filter((event) => event.defaultPrevented)).toEqual([]);
  });

  it("stay with a sheet that leaves Escape to the page", () => {
    const ctx = chrome('<div id="pb-sheet" data-pb-over><button id="row">Logo</button></div>');
    const row = document.getElementById("row");

    CANVAS_KEYS.forEach((init) => key(init, row));
    escape(row);

    expect(ctx.pushed).toEqual([["shortcut", { key: "escape", node_id: "h1" }]]);
  });

  it("stay with Gervaz's question, Escape too, which it answers itself", () => {
    const ctx = chrome('<div data-role="gervaz-question"><button id="no">Keep it</button></div>');
    const no = document.getElementById("no");

    CANVAS_KEYS.forEach((init) => key(init, no));
    escape(no);

    expect(ctx.pushed).toEqual([]);
  });

  it("act again once the window has gone", () => {
    const ctx = chrome(SOURCE_MODAL, "test.stage");
    document.getElementById("pb-source-modal").remove();

    key({ key: "Delete", code: "Delete" });

    expect(ctx.pushed).toEqual([["shortcut", { key: "delete", node_id: "h1" }]]);
  });

  it("act beside a panel that is no window", () => {
    const ctx = chrome('<aside role="dialog"><button id="tab">Step</button></aside>', "test.stage");

    key({ key: "Delete", code: "Delete" }, document.getElementById("tab"));

    expect(ctx.pushed).toEqual([["shortcut", { key: "delete", node_id: "h1" }]]);
  });

  // An editor kind's ⌘S opens a window, which would take the place of the open one.
  it("⌘S saves the page from its Code window, and opens nothing over a kind's window", () => {
    const save = { metaKey: true, key: "s", code: "KeyS" };

    const page = chrome(SOURCE_MODAL);
    key(save);
    expect(page.pushed).toEqual([["shortcut", { key: "save", node_id: "h1" }]]);

    hooks.PbShortcuts.destroyed.call(live.pop());
    const stage = chrome(SOURCE_MODAL, "test.stage");
    expect(key(save).defaultPrevented).toBe(true);
    expect(stage.pushed).toEqual([]);
  });

  // The window's own listener is in this document, so a key pressed in the canvas frame passes it by.
  it("holds the keys the canvas frame forwards, but Escape", () => {
    const ctx = chrome(SOURCE_MODAL);
    const forward = (shortcut) =>
      window.dispatchEvent(
        new MessageEvent("message", { data: { pb: true, kind: "shortcut", key: shortcut, node_id: "h1" } }),
      );

    ["delete", "undo", "paste", "escape"].forEach(forward);

    expect(ctx.pushed).toEqual([["shortcut", { key: "escape", node_id: "h1", typing: false }]]);
  });
});

describe("escape with no modal of that kind open", () => {
  it("is the editor's: it clears the selection and closes the sheet", () => {
    const ctx = chrome();

    escape();

    expect(ctx.pushed).toEqual([["shortcut", { key: "escape", node_id: "h1" }]]);
  });

  // The media preview binds no escape of its own, and Settings drops its
  // binding while a sheet is over it: the editor's `shortcut("escape", …)` is what closes each, so
  // neither carries the mark and the hook must still push.
  it("still reaches the editor for an overlay that does not close itself", () => {
    const ctx = chrome(
      '<div id="pb-media-preview"><div></div></div>' +
        '<div id="pb-settings-modal" class="hidden" phx-key="escape"><section></section></div>',
    );

    escape();

    expect(ctx.pushed).toEqual([["shortcut", { key: "escape", node_id: "h1" }]]);
  });
});
