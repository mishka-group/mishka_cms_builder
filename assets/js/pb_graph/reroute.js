// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// A line's route set by hand. `PbGraph` (`../pb_graph.js`) mixes these in.
//
//   * A chosen line shows a handle on the leg it turns on (`data-edge-bend`). Dragging it moves
//     that leg across itself, the legs either side stretching to meet it, drawn as the pointer
//     goes; the release pushes `graph_route` once with `bend`, the stage px it moved, which the
//     server adds to the line's stored bend (`MishkaCmsBuilder.Graph.Route`). Escape, or a release
//     that did not move, puts it back.
//   * A drag from the port a line starts at draws one more line from there, so the first stays, unless
//     the person chose that line: then its end is carried. The line just drawn is chosen by the page,
//     not by the person (`drawn`).
//   * A line's end is carried with a plain drag from its ringed port (or, on a chosen line, its end
//     handle): while it is carried the card under the pointer shows its ports and the one nearest
//     the pointer is lit. Let go on a port of the same card and the hook pushes `graph_route`
//     (`id`, `end`, `side`), so the line leaves or enters there from now on; let go on another
//     card and it pushes `graph_reconnect` with `to`, and the `side` when a port was lit.

import { bendLeg, bendPoints, labelAt, pathOf, readPoints } from "./geometry.js";

const TRAVEL = 3;

export const Reroute = {
  bendDown(event, handle) {
    if (event.button !== 0) return;
    const id = handle.dataset.edgeBend;
    const path = this.el.querySelector(`path[data-edge="${CSS.escape(id)}"]`);
    const points = path && readPoints(path.dataset.points);
    const index = points && bendLeg(points);
    if (index === null || !points) return;
    event.preventDefault();
    event.stopPropagation();
    this.cancel();
    this.endBend();

    this.bend = {
      id,
      path,
      handle,
      points,
      index,
      axis: handle.dataset.axis === "x" ? "x" : "y",
      start: this.stagePoint(event.clientX, event.clientY),
      client: [event.clientX, event.clientY],
      by: 0,
      moved: false,
      d: path.getAttribute("d"),
      at: [handle.getAttribute("x"), handle.getAttribute("y")],
    };
    this.onBendMove ||= (e) => this.bendMove(e);
    this.onBendUp ||= (e) => this.bendUp(e);
    this.onBendKey ||= (e) => e.key === "Escape" && this.endBend(true);
    window.addEventListener("pointermove", this.onBendMove);
    window.addEventListener("pointerup", this.onBendUp);
    window.addEventListener("pointercancel", this.onBendKey);
    window.addEventListener("keydown", this.onBendKey);
  },

  bendMove(event) {
    const bend = this.bend;
    if (!bend) return;
    const [sx, sy] = bend.client;
    if (!bend.moved && Math.hypot(event.clientX - sx, event.clientY - sy) < TRAVEL) return;
    bend.moved = true;
    const at = this.stagePoint(event.clientX, event.clientY);
    bend.by = Math.round(bend.axis === "y" ? at.y - bend.start.y : at.x - bend.start.x);
    this.paintBend(bend, bendPoints(bend.points, bend.index, bend.axis, bend.by));
  },

  paintBend(bend, points) {
    const d = pathOf(points);
    bend.path.setAttribute("d", d);
    this.hit(bend.id)?.setAttribute("d", d);
    this.placeDots(bend.id, points);
    const label = this.label(bend.id);
    if (label) {
      const [lx, ly] = labelAt(points);
      label.style.left = `${lx}px`;
      label.style.top = `${ly}px`;
    }
    const [x, y] = bend.at.map(Number);
    bend.handle.setAttribute("x", bend.axis === "x" ? x + bend.by : x);
    bend.handle.setAttribute("y", bend.axis === "y" ? y + bend.by : y);
  },

  bendUp(event) {
    const bend = this.bend;
    if (!bend) return;
    this.bendMove(event);
    if (!bend.moved || bend.by === 0) return this.endBend(true);
    this.endBend(false);
    this.swallow();
    Promise.resolve(this.pushEvent("graph_route", { id: bend.id, bend: bend.by })).catch(() => {});
  },

  // Stops the bend's drag; `back` draws the line as it was.
  endBend(back = false) {
    const bend = this.bend;
    if (!bend) return;
    this.bend = null;
    window.removeEventListener("pointermove", this.onBendMove);
    window.removeEventListener("pointerup", this.onBendUp);
    window.removeEventListener("pointercancel", this.onBendKey);
    window.removeEventListener("keydown", this.onBendKey);
    if (!back) return;
    bend.path.setAttribute("d", bend.d);
    this.hit(bend.id)?.setAttribute("d", bend.d);
    this.placeDots(bend.id, bend.points);
    bend.handle.setAttribute("x", bend.at[0]);
    bend.handle.setAttribute("y", bend.at[1]);
  },

  // A ringed port a line ends on, within `reach` stage px of `at`: the chosen line's first, so a
  // press on a port two lines share carries the one chosen. A stand-in for an end handle.
  dotNear(at, reach) {
    const chosen = this.el.querySelector("[data-label-for][data-chosen]")?.dataset.labelFor;
    const dots = Array.from(this.el.querySelectorAll("[data-edge-dot]")).sort(
      (a, b) => (b.dataset.edgeDot === chosen) - (a.dataset.edgeDot === chosen),
    );
    for (const dot of dots) {
      const dx = Number(dot.getAttribute("cx")) - at.x;
      const dy = Number(dot.getAttribute("cy")) - at.y;
      if (Math.hypot(dx, dy) <= reach)
        return { dataset: { edgeOf: dot.dataset.edgeDot, edgeEnd: dot.dataset.dotEnd } };
    }
    return null;
  },

  // The port a new line starts from when the end `handle` pressed is where a line starts and the
  // person did not choose that line; null when the press carries the end.
  startPort(handle) {
    const { edgeOf: id, edgeEnd: end } = handle.dataset;
    const chosen = this.el.querySelector("[data-label-for][data-chosen]")?.dataset.labelFor;
    if (end !== "from" || (id === chosen && id !== this.drawn)) return null;
    const path = this.el.querySelector(`path[data-edge="${CSS.escape(id)}"]`);
    return path && this.portEl(path.dataset.from, path.dataset.fromSide);
  },

  // The port of the card `over` nearest the pointer, lit, when it is within `reach` stage px.
  litPort(connect, over, at, reach, nearest) {
    const was = connect.port;
    const port = over ? nearest : null;
    connect.port = port && port.distance <= reach ? { ...port, of: over } : null;
    if (was && (!connect.port || was.of !== over || was.side !== connect.port.side))
      delete this.portEl(was.of, was.side)?.dataset.lit;
    if (connect.port) {
      const el = this.portEl(over, connect.port.side);
      if (el) el.dataset.lit = "true";
    }
  },

  portEl(of, side) {
    return this.el.querySelector(
      `[data-port="${CSS.escape(side)}"][data-port-of="${CSS.escape(of)}"]`,
    );
  },
};
