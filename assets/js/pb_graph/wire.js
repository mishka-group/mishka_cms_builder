// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// A line drawn with the keyboard alone. `PbGraph` (`../pb_graph.js`) mixes these in; they listen
// before every other key on the page while a line is being drawn, so the arrow keys choose a card
// instead of moving one.
//
//   * Enter or Space on a focused port starts a line from it: the hook asks the server which cards
//     the kind would take it to (`graph_connect_start`, as a drag does), lights them, and draws the
//     line to the nearest. The arrow keys go to the next or the previous of them, nearest first,
//     each scrolled into view; Enter pushes `graph_connect` once, so the kind's `check/3` decides
//     as it does for a drag; Escape, Tab or a press elsewhere stops with nothing made.
//   * Enter or Space on a chosen line's end handle carries that end the same way, and Enter pushes
//     `graph_reconnect` (`id`, `end`, `to`) when the card chosen is not the one it joins now.
//   * Enter or Space on a line chooses it and opens its menu, as a press does; Escape closes the
//     menu and gives the focus back to the line, and Delete then removes it through the page's own
//     keys. The keyboard reaches a line through its stop (`data-line-of`), drawn in its source
//     card right after the card's own buttons, so Tab goes from a card to the lines leaving it;
//     the wide, unseen hit path stays out of the Tab order, since every line is drawn under the
//     cards.
//
// Every step is said in the canvas's note (`role="status"`, `aria-live="polite"`), in the words the
// server put on the canvas (`data-note-wire-*`), so a screen reader follows it.

import { portPoint, sideFacing, pathOf, connectPath, readPoints } from "./geometry.js";

const PRESS = ["Enter", " "];

const said = (template, values) =>
  Object.entries(values).reduce((text, [key, value]) => text.replaceAll(`{${key}}`, value), template || "");

export const Wire = {
  wireKey(event) {
    const connect = this.connecting;
    if (connect?.keyboard) return this.wireStep(event, connect);
    if (!PRESS.includes(event.key) || event.metaKey || event.ctrlKey || event.altKey) return;
    if (this.menu && !this.menu.ready) return;
    const target = event.target;
    if (!target?.closest || !this.el.contains(target)) return;

    const stop = target.closest("[data-line-of]");
    const hit = target.closest("[data-edge-hit]") || (stop && this.hit(stop.dataset.lineOf));
    if (hit) {
      event.preventDefault();
      this.pushEvent("select", { type: "edge", id: hit.dataset.edgeHit });
      this.lineKey(hit, stop || hit);
      return;
    }
    if (this.el.dataset.editable !== "true") return;

    const port = target.closest("[data-port]");
    const handle = target.closest("[data-edge-end]");
    if (!port && !handle) return;
    event.preventDefault();
    event.stopImmediatePropagation();
    if (port) this.wireFrom(port);
    else this.wireEnd(handle);
  },

  // A line from a port: the server says which cards may take it, nearest first.
  wireFrom(port) {
    const from = port.dataset.portOf;
    const card = this.end(from);
    if (!card) return;
    this.cancel();
    this.endConnect();

    const connect = {
      keyboard: true,
      focus: port,
      from,
      side: port.dataset.port,
      start: portPoint(this.endBox(card), port.dataset.port, Number(port.dataset.portY) || null),
      targets: null,
      order: [],
      at: -1,
      over: null,
      line: this.connectLine(),
    };
    this.connecting = connect;
    card.dataset.connect = "from";

    Promise.resolve(this.pushEvent("graph_connect_start", { from }))
      .then((reply) => this.wireLit(connect, reply?.targets || []))
      .catch(() => this.wireLit(connect, []));
  },

  // A chosen line's end, carried to another card: every card may take it, as with the pointer.
  wireEnd(handle) {
    const id = handle.dataset.edgeOf;
    const path = this.el.querySelector(`path[data-edge="${CSS.escape(id)}"]`);
    if (!path) return;
    this.cancel();
    this.endConnect();

    const points = readPoints(path.dataset.points);
    const end = handle.dataset.edgeEnd;
    const connect = {
      keyboard: true,
      focus: handle,
      edge: id,
      end,
      from: end === "to" ? path.dataset.from : path.dataset.to,
      now: end === "to" ? path.dataset.to : path.dataset.from,
      side: end === "to" ? path.dataset.fromSide : path.dataset.toSide,
      start: end === "to" ? points[0] : points[points.length - 1],
      targets: null,
      order: [],
      at: -1,
      over: null,
      path,
      line: this.connectLine(),
    };
    path.style.opacity = "0.25";
    this.connecting = connect;
    this.wireLit(connect, Object.keys(this.endBoxes()).filter((card) => card !== connect.from));
  },

  wireLit(connect, targets) {
    if (this.connecting !== connect) return;
    const boxes = this.endBoxes();
    const [sx, sy] = connect.start;
    const away = (id) => {
      const box = boxes[id];
      return Math.hypot(box.x + box.w / 2 - sx, box.y + box.h / 2 - sy);
    };

    connect.targets = new Set(targets);
    connect.order = targets.filter((id) => boxes[id]).sort((a, b) => away(a) - away(b));
    this.el.querySelectorAll("[data-end]").forEach((card) => {
      if (card.dataset.end === connect.from && !connect.targets.has(connect.from)) return;
      card.dataset.connect = connect.targets.has(card.dataset.end) ? "target" : "dull";
    });

    if (connect.order.length === 0) {
      this.wireStop(this.el.dataset.noteWireNone);
      return;
    }
    this.wireTo(connect, 0, this.el.dataset.noteWireStart);
  },

  wireTo(connect, at, lead = "") {
    const count = connect.order.length;
    connect.at = (at + count) % count;
    const id = connect.order[connect.at];
    const box = this.endBoxes()[id];
    this.markOver(connect, id);
    const point = sideFacing(box, connect.start).point;
    connect.line?.setAttribute("d", pathOf(connectPath(connect.start, connect.side, point)));

    const target = this.end(id);
    const card = target?.closest("[data-card]");
    if (card) this.reveal(card.dataset.id);
    const where = said(this.el.dataset.noteWireTo, {
      name: target?.dataset.label || id,
      number: connect.at + 1,
      count,
    });
    this.note([lead, where].filter(Boolean).join(" "));
  },

  // The keys while a line is drawn: nothing else on the page hears them.
  wireStep(event, connect) {
    if (event.key === "Tab") return this.wireStop(this.el.dataset.noteWireStopped);
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key];
    if (!step && !PRESS.includes(event.key) && event.key !== "Escape") return;
    event.preventDefault();
    event.stopImmediatePropagation();

    if (event.key === "Escape") return this.wireStop(this.el.dataset.noteWireStopped);
    if (connect.order.length === 0) return;
    if (step) return this.wireTo(connect, connect.at + step);

    const to = connect.order[connect.at];
    const focus = connect.focus;
    this.endConnect();
    focus?.focus?.();
    if (!connect.edge) this.pushEvent("graph_connect", { from: connect.from, to });
    else if (to !== connect.now)
      this.pushEvent("graph_reconnect", { id: connect.edge, end: connect.end, to });
  },

  wireStop(sentence) {
    const focus = this.connecting?.focus;
    this.endConnect();
    focus?.focus?.();
    this.note(sentence);
  },

  wireAway() {
    if (this.connecting?.keyboard) this.wireStop(this.el.dataset.noteWireStopped);
  },
};
