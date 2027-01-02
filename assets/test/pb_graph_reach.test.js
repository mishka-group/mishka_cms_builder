// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// A card goes as far left and up as it goes right and down: the stage reaches there with it, the
// view stays still, and where a drop on another card lands is shown while the card is still held.

import { afterEach, describe, expect, it, vi } from "vitest";
import hooks from "../js/index.js";
import { spot } from "../js/pb_graph/geometry.js";

const AIR = 600;

// "work" at 100,40 and "done" at 430,260, no line between them, on a stage that sits `AIR` px into
// the scroll area and is drawn, as a browser draws it, its own margins in from there.
function markup(zoom = 100) {
  document.body.innerHTML = `
    <div id="pb-graph" data-editable="true" data-note-watching="Nothing can change while this runs."
      data-note-settled="It moved to the nearest free place." data-say-lands="Lands on the outline">
      <p id="note" data-graph-note></p>
      <button id="way" data-graph-note-way>Back to editing</button>
      <div id="viewport" data-graph-viewport style="overflow:auto">
        <div id="air" data-graph-air style="padding:${AIR}px">
          <div id="stage" data-graph-stage data-zoom="${zoom}" data-w="1000" data-h="600"
            data-left="0" data-top="0" data-min="30" data-max="150" data-step="10"
            style="--pb-graph-zoom:${zoom / 100}; width:1000px; height:600px; margin-left:0px; margin-top:0px">
            <svg id="svg"></svg>
            <section id="work" data-card data-id="work" data-x="100" data-y="40" data-selected
              style="left:100px; top:40px; width:262px; height:120px">
              <button id="grip" data-grip>Work</button>
            </section>
            <section id="done" data-card data-id="done" data-x="430" data-y="260"
              style="left:430px; top:260px; width:262px; height:120px">
              <button data-grip>Done</button>
            </section>
          </div>
        </div>
      </div>
      <div id="map" data-minimap><span id="frame" data-minimap-frame></span></div>
    </div>`;

  const viewport = $("viewport");
  Object.defineProperty(viewport, "clientWidth", { value: 600 });
  Object.defineProperty(viewport, "clientHeight", { value: 400 });
  viewport.getBoundingClientRect = () => ({ left: 0, top: 0, right: 600, bottom: 400 });
  const stage = $("stage");
  const margin = (side) => Number.parseFloat(stage.style[side]) || 0;
  const scale = () => Number(stage.dataset.zoom) / 100;
  stage.getBoundingClientRect = () => ({
    left: AIR + margin("marginLeft") * scale() - viewport.scrollLeft,
    top: AIR + margin("marginTop") * scale() - viewport.scrollTop,
  });
  $("map").getBoundingClientRect = () => ({ left: 1000, top: 500, width: 130, height: 60 });
  return $("pb-graph");
}

const live = [];

function mount(el, answer = () => ({ ok: true })) {
  const pushed = [];
  const hook = Object.create(hooks.PbGraph);
  hook.el = el;
  hook.pushEvent = (event, payload) => {
    pushed.push([event, payload]);
    return Promise.resolve().then(() => answer(event, payload));
  };
  hook.handleEvent = () => {};
  hook.mounted();
  live.push(hook);
  return { hook, pushed };
}

const $ = (id) => document.getElementById(id);
const named = (pushed, name) => pushed.filter(([event]) => event === name);
const settled = () => new Promise((done) => setTimeout(done, 0));
const landing = () => document.querySelector("[data-graph-landing]");

const pointer = (type, x, y, init = {}) =>
  new PointerEvent(type, { bubbles: true, button: 0, pointerId: 1, clientX: x, clientY: y, ...init });

const key = (name) => new KeyboardEvent("keydown", { key: name, bubbles: true, cancelable: true });

// Where a card is drawn on the screen: the stage's zero point, its place and the drag's shift.
function shown(id) {
  const rect = $("stage").getBoundingClientRect();
  const zoom = Number($("stage").dataset.zoom) / 100;
  const [dx, dy] = ($(id).style.transform.match(/-?\d+/g) || [0, 0]).map(Number);
  return [
    rect.left + (Number($(id).dataset.x) + dx) * zoom,
    rect.top + (Number($(id).dataset.y) + (dy || 0)) * zoom,
  ];
}

// The server's patch: cards at new places, and the room the stage reaches left of and above zero.
function patch(hook, places, [left, top]) {
  hook.beforeUpdate?.();
  for (const [id, [x, y]] of Object.entries(places)) {
    Object.assign($(id).dataset, { x: String(x), y: String(y) });
    Object.assign($(id).style, { left: `${x}px`, top: `${y}px` });
  }
  Object.assign($("stage").dataset, { left: String(left), top: String(top) });
  Object.assign($("stage").style, { marginLeft: `${left}px`, marginTop: `${top}px` });
  hook.updated();
}

afterEach(() => {
  for (const hook of live.splice(0)) hook.destroyed();
  vi.useRealTimers();
  document.body.innerHTML = "";
});

describe("PbGraph carries a card left of and above every other", () => {
  it("places it where it was let go, past the old edge, and holds it there till the patch", async () => {
    const { hook, pushed } = mount(markup());
    const still = shown("done");
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 10 - 400, y + 10 - 300));
    expect(shown("work")).toEqual([x - 400, y - 300]);
    expect(shown("done")).toEqual(still);

    window.dispatchEvent(pointer("pointerup", x + 10 - 400, y + 10 - 300));
    expect(named(pushed, "graph_place")).toEqual([["graph_place", { id: "work", x: -300, y: -260 }]]);

    patch(hook, { work: [-300, -260] }, [308, 268]);
    await settled();
    expect(shown("work")).toEqual([x - 400, y - 300]);
    expect(shown("done")).toEqual(still);
    expect($("note").dataset.shown).toBeUndefined();
  });

  it("does the same under a finger", () => {
    const { pushed } = mount(markup());
    const [x, y] = shown("work");
    const finger = (type, x, y) => pointer(type, x, y, { pointerType: "touch", isPrimary: true });

    $("grip").dispatchEvent(finger("pointerdown", x + 10, y + 10));
    window.dispatchEvent(finger("pointermove", x - 190, y - 90));
    window.dispatchEvent(finger("pointerup", x - 190, y - 90));

    expect(named(pushed, "graph_place")).toEqual([["graph_place", { id: "work", x: -100, y: -60 }]]);
  });

  it("counts the zoom, so the card and the view stay where they are at 50% too", () => {
    const { hook } = mount(markup(50));
    const still = shown("done");
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 10 - 200, y + 10));
    window.dispatchEvent(pointer("pointerup", x + 10 - 200, y + 10));
    patch(hook, { work: [-300, 40] }, [308, 0]);

    expect(shown("work")).toEqual([x - 200, y]);
    expect(shown("done")).toEqual(still);
  });

  it("grows the stage to the left under the card, never more than 1600 px past the server's", () => {
    const { hook } = mount(markup());
    const still = shown("done");

    hook.grow({ cards: ["work"], dx: -900, dy: -200 });
    expect($("stage").style.marginLeft).toBe("808px");
    expect($("stage").style.marginTop).toBe("168px");
    expect(shown("done")).toEqual(still);

    hook.grow({ cards: ["work"], dx: -50000, dy: 0 });
    expect($("stage").style.marginLeft).toBe("1600px");
  });

  it("scrolls on past the left edge while the card is held there", () => {
    vi.useFakeTimers({ toFake: ["requestAnimationFrame", "cancelAnimationFrame"] });
    mount(markup());
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", 2, y + 10));
    for (let i = 0; i < 120; i++) vi.advanceTimersToNextFrame();

    expect(Number.parseInt($("work").style.transform.match(/-?\d+/)[0], 10)).toBeLessThan(-1200);
    expect($("viewport").scrollLeft).toBeGreaterThan(0);
    expect(shown("work")[0]).toBeCloseTo(2 - 10, 0);
  });

  it("moves there with the arrow keys", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { pushed } = mount(markup());

    for (let i = 0; i < 15; i++) document.body.dispatchEvent(key("ArrowLeft"));
    for (let i = 0; i < 7; i++) document.body.dispatchEvent(key("ArrowUp"));
    vi.advanceTimersByTime(600);

    expect(named(pushed, "graph_place")).toEqual([["graph_place", { id: "work", x: -20, y: -16 }]]);
  });

  it("takes a point of the bare stage left of zero as it is", () => {
    expect(spot({ x: -40.4, y: -12.6 })).toEqual({ x: -40, y: -13 });
  });
});

describe("PbGraph's view on a stage that reaches left and up", () => {
  it("stays still for a person who only looks when somebody else places a card out there", () => {
    const { hook } = mount(markup());
    const still = shown("done");

    patch(hook, { work: [-700, -80] }, [708, 88]);
    expect(shown("done")).toEqual(still);

    patch(hook, { work: [100, 40] }, [0, 0]);
    expect(shown("done")).toEqual(still);
  });

  it("stays still when the room under the view itself goes: that much of it is kept", () => {
    const { hook } = mount(markup());
    patch(hook, { work: [-1500, 40] }, [1508, 0]);
    $("viewport").scrollLeft = 300;
    hook.beforeUpdate();
    const still = shown("done");

    patch(hook, { work: [100, 40] }, [0, 0]);

    expect(shown("done")).toEqual(still);
    expect($("viewport").scrollLeft).toBeGreaterThanOrEqual(0);
  });

  it("goes on with a pan from where the view now is", () => {
    const { hook } = mount(markup());

    $("stage").dispatchEvent(pointer("pointerdown", 300, 200));
    window.dispatchEvent(pointer("pointermove", 280, 200));
    const [x] = shown("done");
    patch(hook, { work: [-300, 40] }, [308, 0]);
    window.dispatchEvent(pointer("pointermove", 270, 200));

    expect(shown("done")[0]).toBe(x - 10);
  });

  it("fits every card, the one left of zero too", () => {
    const { hook } = mount(markup());
    patch(hook, { work: [-200, -100] }, [208, 108]);

    hook.fit();

    for (const id of ["work", "done"]) {
      const [x, y] = shown(id);
      const zoom = Number($("stage").dataset.zoom) / 100;
      expect(x).toBeGreaterThanOrEqual(0);
      expect(y).toBeGreaterThanOrEqual(0);
      expect(x + 262 * zoom).toBeLessThanOrEqual(600);
      expect(y + 120 * zoom).toBeLessThanOrEqual(400);
    }
  });

  it("shows and moves the minimap's frame over the whole stage", () => {
    const { hook } = mount(markup());
    patch(hook, { work: [-300, 40] }, [300, 0]);

    $("map").dispatchEvent(pointer("pointerdown", 1000, 500));
    expect($("viewport").scrollLeft).toBe(AIR - 300);
    expect($("frame").style.left).toBe("0%");

    window.dispatchEvent(pointer("pointermove", 1130, 500));
    expect($("viewport").scrollLeft).toBe(AIR + 1300 - 300);
    expect(Number.parseFloat($("frame").style.width)).toBeCloseTo((300 / 1300) * 100, 3);
    window.dispatchEvent(pointer("pointerup", 1130, 500));
  });
});

describe("PbGraph shows where a card lands while it is held", () => {
  const beside = { work: [730, 260] };
  const answer = (lands) => (event) => (event === "graph_drag" ? { routes: {}, seq: 1, lands } : { ok: true });

  it("draws the outline of the place beside another card, and says so", async () => {
    const { hook } = mount(markup(), answer(beside));
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 310, y + 210));
    await settled();

    expect(landing().style.left).toBe("730px");
    expect(landing().style.top).toBe("260px");
    expect(landing().style.width).toBe("262px");
    expect(landing().style.height).toBe("120px");
    const pill = document.querySelector("[data-graph-pill]");
    expect(pill.textContent).toBe("Lands on the outline");
    expect(pill.style.whiteSpace).toBe("normal");
    expect(pill.style.textOverflow).toBe("");

    window.dispatchEvent(pointer("pointerup", x + 310, y + 210));
    patch(hook, { work: [730, 260] }, [0, 0]);
    await settled();
    expect(landing()).toBe(null);
    expect($("note").dataset.shown).toBeUndefined();
  });

  it("draws none over free stage, and takes it away on Escape", async () => {
    const replies = [{}, beside];
    mount(markup(), (event) =>
      event === "graph_drag" ? { routes: {}, seq: 1, lands: replies.shift() } : { ok: true },
    );
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 20, y + 20));
    await settled();
    expect(landing()).toBe(null);
    window.dispatchEvent(pointer("pointerup", x + 20, y + 20));
    await settled();

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 310, y + 210));
    await settled();
    expect(landing()).not.toBe(null);
    window.dispatchEvent(key("Escape"));
    expect(landing()).toBe(null);
  });

  it("says nothing of a card let go on free stage just after an outline", async () => {
    const { hook } = mount(markup(), answer(beside));
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 310, y + 210));
    await settled();
    window.dispatchEvent(pointer("pointermove", x + 10, y - 290));
    window.dispatchEvent(pointer("pointerup", x + 10, y - 290));
    patch(hook, { work: [100, -260] }, [0, 268]);
    await settled();

    expect($("note").dataset.shown).toBeUndefined();
  });

  it("says it after the release when the card was let go before the answer came", async () => {
    const { hook } = mount(markup(), (event) =>
      event === "graph_drag" ? new Promise(() => {}) : { ok: true },
    );
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x + 310, y + 210));
    window.dispatchEvent(pointer("pointerup", x + 310, y + 210));
    patch(hook, { work: [730, 260] }, [0, 0]);
    await settled();

    expect($("note").textContent).toBe("It moved to the nearest free place.");
    expect($("note").dataset.shown).toBe("true");
  });
});

describe("PbGraph on a canvas nobody may change now", () => {
  const frozen = () => {
    const el = markup();
    el.dataset.editable = "false";
    return mount(el);
  };

  it("says why on a press and a drag, with the way out, and the card does not follow", () => {
    const { pushed } = frozen();
    const [x, y] = shown("work");

    $("grip").dispatchEvent(pointer("pointerdown", x + 10, y + 10));
    window.dispatchEvent(pointer("pointermove", x - 100, y + 10));

    expect($("note").textContent).toBe("Nothing can change while this runs.");
    expect($("note").dataset.way).toBe("true");
    expect($("work").style.transform).toBe("");
    expect(pushed).toEqual([]);
  });

  it("says it on an arrow key with a card chosen, and nothing with none", () => {
    const { pushed } = frozen();

    document.body.dispatchEvent(key("ArrowLeft"));
    expect($("note").textContent).toBe("Nothing can change while this runs.");
    expect($("note").dataset.way).toBe("true");
    expect($("work").style.transform).toBe("");
    expect(pushed).toEqual([]);

    $("note").textContent = "";
    delete $("work").dataset.selected;
    document.body.dispatchEvent(key("ArrowLeft"));
    expect($("note").textContent).toBe("");
  });

  it("offers no way out beside a sentence that has none", () => {
    const { hook } = frozen();
    hook.watching();
    expect($("note").dataset.way).toBe("true");
    hook.note("Some groups are off screen.");

    expect($("note").textContent).toBe("Some groups are off screen.");
    expect($("note").dataset.way).toBeUndefined();
  });

  it("stays while the person is on its button, and goes after", () => {
    vi.useFakeTimers({ toFake: ["setTimeout", "clearTimeout"] });
    const { hook } = frozen();

    hook.watching();
    $("way").focus();
    vi.advanceTimersByTime(6000);
    expect($("note").dataset.shown).toBe("true");

    $("way").blur();
    vi.advanceTimersByTime(6000);
    expect($("note").dataset.shown).toBeUndefined();
    expect($("note").dataset.way).toBeUndefined();
  });
});
