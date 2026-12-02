// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S HANDS: what `Phoenix.LiveView.JS` cannot do on the graph canvas
// (`MishkaCmsBuilderWeb.Live.GraphCanvas`), because each of these follows the pointer between two
// events and a round trip per move would drag the card behind the mouse.
//
//   * A container is moved by its title. While the pointer is down the card, and every container
//     inside it, follows the pointer with a CSS `transform`, and every line joined to them is
//     STRETCHED each move: the end on the card moves with it, and the corner next to it keeps its
//     first leg straight (`stretch`), from the line's `data-points` and the side it leaves or enters
//     by. At most every 50 ms, one at a time, the hook asks the server for the real lines there
//     (`graph_drag`, which changes nothing); an answer older than the last one drawn is dropped,
//     and the stretch goes on from the newest answer. On release the hook pushes `graph_place`
//     ONCE with where the card landed, in stage pixels (the pointer's travel divided by the CSS
//     zoom), and keeps the card there until the answer: `ok` and the server's patch has drawn it
//     there; `ok: false` (refused, or another tab holds the editor), no answer, or a lost socket,
//     and the card and its lines go back to where they were. Escape or a cancelled pointer puts
//     them back too. A patch that arrives during a drag (a save, a run's dots) does not break it:
//     `updated()` draws the drag again over it. A press that did not travel is a click, and is
//     left to `phx-click`.
//   * A library entry or a node is dragged with the browser's own drag and drop, and dropped on a
//     container: `graph_drop` with the entry, or `graph_move` with the node.
//   * "Fit" asks for the zoom at which the whole stage fits the viewport: only the browser knows the
//     viewport's size, so the server sends `pb:graph-fit` and the hook answers `graph_zoom` with
//     the percent, inside the stage's `data-min`..`data-max`.
//   * A press on the minimap scrolls the viewport there, and the minimap's frame follows the scroll.
//
// Pure geometry is exported so it can be tested without a page.

// The zoom, in percent, at which a `w` by `h` stage fits a `vw` by `vh` viewport, stepped down to
// a multiple of `step` and kept inside `min`..`max`.
export function fitZoom({ w, h, vw, vh, min, max, step }) {
  if (!(w > 0 && h > 0 && vw > 0 && vh > 0)) return null;
  const raw = Math.floor(Math.min(vw / w, vh / h) * 100);
  const stepped = Math.floor(raw / step) * step;
  return Math.min(max, Math.max(min, stepped));
}

// Where a card lands: its start plus the pointer's travel in stage pixels, never past the 8 px edge.
export function landed({ x, y, dx, dy, zoom }) {
  return {
    x: Math.max(8, Math.round(x + dx / zoom)),
    y: Math.max(8, Math.round(y + dy / zoom)),
  };
}

const across = (side) => side === "left" || side === "right";

// An orthogonal line with one end moved by `dx`, `dy`: the end moves, and the corner next to it
// moves along with it on the axis across its first leg, so every leg stays horizontal or vertical.
// `from` and `to` say which ends sit on the dragged cards; both moved is the whole line moved. A
// line of a single leg gets two corners halfway first, so it can bend.
export function stretch({ points, fromSide, toSide, from, to, dx, dy }) {
  if (from && to) return points.map(([x, y]) => [x + dx, y + dy]);

  let line = points.map(([x, y]) => [x, y]);
  if (!from && !to) return line;
  if (line.length === 2) line = elbow(line, fromSide);

  const last = line.length - 1;
  if (from) bend(line, 0, 1, fromSide, dx, dy);
  if (to) bend(line, last, last - 1, toSide, dx, dy);
  return line;
}

function elbow([[x1, y1], [x2, y2]], side) {
  if (across(side)) {
    const mx = Math.round((x1 + x2) / 2);
    return [[x1, y1], [mx, y1], [mx, y2], [x2, y2]];
  }
  const my = Math.round((y1 + y2) / 2);
  return [[x1, y1], [x1, my], [x2, my], [x2, y2]];
}

function bend(line, end, next, side, dx, dy) {
  line[end] = [line[end][0] + dx, line[end][1] + dy];
  if (across(side)) line[next] = [line[next][0], line[next][1] + dy];
  else line[next] = [line[next][0] + dx, line[next][1]];
}

// The SVG `d` of a line, as the server writes it: a move, then `H` or `V` per leg (`L` otherwise).
export function pathOf(points) {
  const [[x, y], ...rest] = points;
  const legs = [];
  let at = [x, y];
  for (const [px, py] of rest) {
    if (py === at[1]) legs.push(`H${px}`);
    else if (px === at[0]) legs.push(`V${py}`);
    else legs.push(`L${px} ${py}`);
    at = [px, py];
  }
  return [`M${x} ${y}`, ...legs].join(" ");
}

// Where a label sits on a line: the middle of its middle leg.
export function labelAt(points) {
  const leg = Math.floor((points.length - 1) / 2);
  const [x1, y1] = points[leg];
  const [x2, y2] = points[Math.min(leg + 1, points.length - 1)];
  return [Math.round((x1 + x2) / 2), Math.round((y1 + y2) / 2)];
}

// `data-points` ("x,y x,y …") as `[[x, y], …]`.
export function readPoints(text) {
  return (text || "")
    .trim()
    .split(/\s+/)
    .filter(Boolean)
    .map((pair) => pair.split(",").map(Number));
}

const TRAVEL = 3;
const ASK_EVERY = 50;
const ENTRY = "application/x-pb-graph-entry";
const NODE = "application/x-pb-graph-node";

const PbGraph = {
  mounted() {
    this.viewport = () => this.el.querySelector("[data-graph-viewport]");
    this.stage = () => this.el.querySelector("[data-graph-stage]");
    this.zoom = () => Number(this.stage()?.dataset.zoom || 100) / 100;

    this.onDown = (event) => this.down(event);
    this.onMove = (event) => this.move(event);
    this.onUp = (event) => this.up(event);
    this.onCancel = () => this.cancel();
    this.onKey = (event) => {
      if (event.key === "Escape" && this.drag && !this.drag.pending) this.cancel();
    };
    this.onClickCapture = (event) => {
      if (this.swallowClick) {
        event.stopPropagation();
        event.preventDefault();
        this.swallowClick = false;
      }
    };
    this.onDragStart = (event) => this.dragStart(event);
    this.onDragOver = (event) => this.dragOver(event);
    this.onDrop = (event) => this.drop(event);
    this.onDragEnd = () => this.clearDrop();
    this.onScroll = () => this.paintFrame();
    this.onMiniClick = (event) => this.miniJump(event);

    this.el.addEventListener("pointerdown", this.onDown);
    this.el.addEventListener("click", this.onClickCapture, true);
    document.addEventListener("dragstart", this.onDragStart);
    this.el.addEventListener("dragover", this.onDragOver);
    this.el.addEventListener("drop", this.onDrop);
    document.addEventListener("dragend", this.onDragEnd);
    this.el.addEventListener("click", this.onMiniClick);
    this.viewport()?.addEventListener("scroll", this.onScroll);

    this.handleEvent("pb:graph-fit", () => this.fit());
    this.paintFrame();
  },

  // A patch redraws the cards and lines as the server holds them; a drag going on, or one waiting
  // for its answer, is drawn again over it.
  updated() {
    this.viewport()?.removeEventListener("scroll", this.onScroll);
    this.viewport()?.addEventListener("scroll", this.onScroll);
    this.paintFrame();

    const drag = this.drag;
    if (drag?.pending && this.placedThere(drag)) this.finish();
    else if (drag?.moved) this.paint();
  },

  destroyed() {
    this.el.removeEventListener("pointerdown", this.onDown);
    this.el.removeEventListener("click", this.onClickCapture, true);
    document.removeEventListener("dragstart", this.onDragStart);
    this.el.removeEventListener("dragover", this.onDragOver);
    this.el.removeEventListener("drop", this.onDrop);
    document.removeEventListener("dragend", this.onDragEnd);
    this.el.removeEventListener("click", this.onMiniClick);
    this.unlisten();
    if (this.drag?.timer) clearTimeout(this.drag.timer);
    this.drag = null;
  },

  // THE CARD FOLLOWS, ITS LINES STRETCH, THE SERVER ROUTES THEM AS IT GOES AND PLACES IT ONCE.
  down(event) {
    if (event.button !== 0 || this.el.dataset.editable !== "true" || this.drag?.pending) return;
    const grip = event.target.closest && event.target.closest("[data-grip]");
    const card = grip && grip.closest("[data-card]");
    if (!card || !this.el.contains(card)) return;

    // A drag whose release never came (let go outside the window) is put back first.
    this.cancel();

    const cards = this.carried(card.dataset.id);
    const ends = new Set(cards);
    for (const id of cards) {
      const section = this.card(id);
      const nodes = section ? section.querySelectorAll("[data-graph-node]") : [];
      nodes.forEach((node) => ends.add(node.dataset.graphNode));
    }

    this.drag = {
      id: card.dataset.id,
      cards,
      x: Number(card.dataset.x),
      y: Number(card.dataset.y),
      startX: event.clientX,
      startY: event.clientY,
      zoom: this.zoom(),
      moved: false,
      pending: false,
      dx: 0,
      dy: 0,
      lines: this.lines(ends),
      seq: 0,
      applied: 0,
      asking: false,
      askedAt: 0,
      asked: [0, 0],
      timer: null,
    };

    window.addEventListener("pointermove", this.onMove);
    window.addEventListener("pointerup", this.onUp);
    window.addEventListener("pointercancel", this.onCancel);
    window.addEventListener("keydown", this.onKey);
  },

  // The container `id` and every container inside it, at any depth.
  carried(id) {
    const ids = [id];
    for (let i = 0; i < ids.length; i++) {
      this.el
        .querySelectorAll(`[data-card][data-parent="${CSS.escape(ids[i])}"]`)
        .forEach((inner) => ids.includes(inner.dataset.id) || ids.push(inner.dataset.id));
    }
    return ids;
  },

  card(id) {
    return this.el.querySelector(`[data-card][data-id="${CSS.escape(id)}"]`);
  },

  // Every line with an end in `ends`, as it was drawn when the drag started.
  lines(ends) {
    const lines = [];
    this.el.querySelectorAll("path[data-edge]").forEach((path) => {
      const from = ends.has(path.dataset.from);
      const to = ends.has(path.dataset.to);
      if (!from && !to) return;
      const label = this.label(path.dataset.edge);

      lines.push({
        id: path.dataset.edge,
        from,
        to,
        fromSide: path.dataset.fromSide,
        toSide: path.dataset.toSide,
        d: path.getAttribute("d"),
        label: label && [label.style.left, label.style.top],
        base: { points: readPoints(path.dataset.points), at: [0, 0], label: null },
      });
    });
    return lines;
  },

  label(id) {
    return this.el.querySelector(`[data-label-for="${CSS.escape(id)}"]`);
  },

  move(event) {
    const drag = this.drag;
    if (!drag || drag.pending) return;
    const dx = event.clientX - drag.startX;
    const dy = event.clientY - drag.startY;

    if (!drag.moved && Math.hypot(dx, dy) < TRAVEL) return;
    drag.moved = true;
    drag.dx = Math.round(dx / drag.zoom);
    drag.dy = Math.round(dy / drag.zoom);

    this.paint();
    this.ask();
  },

  // The drag drawn where it is: every carried card moved, every joined line stretched from the
  // newest line the server answered.
  paint() {
    const drag = this.drag;
    for (const id of drag.cards) {
      const card = this.card(id);
      if (!card) continue;
      card.style.transform = `translate(${drag.dx}px, ${drag.dy}px)`;
      card.dataset.dragging = "true";
    }

    for (const line of drag.lines) {
      const path = this.el.querySelector(`path[data-edge="${CSS.escape(line.id)}"]`);
      if (!path || line.base.points.length < 2) continue;
      const rest = [drag.dx - line.base.at[0], drag.dy - line.base.at[1]];
      const points = stretch({ ...line, points: line.base.points, dx: rest[0], dy: rest[1] });
      path.setAttribute("d", pathOf(points));

      const label = this.label(line.id);
      const [lx, ly] =
        rest[0] === 0 && rest[1] === 0 && line.base.label ? line.base.label : labelAt(points);
      if (label) {
        label.style.left = `${lx}px`;
        label.style.top = `${ly}px`;
      }
    }
  },

  // Asks the server for the lines where the card is now: one question at a time, at most every
  // ASK_EVERY ms, and only when the card moved since the last one.
  ask() {
    const drag = this.drag;
    if (!drag || drag.pending || drag.asking || drag.lines.length === 0) return;
    if (drag.asked[0] === drag.dx && drag.asked[1] === drag.dy) return;

    const wait = drag.askedAt + ASK_EVERY - Date.now();
    if (wait > 0) {
      drag.timer ||= setTimeout(() => {
        drag.timer = null;
        if (this.drag === drag) this.ask();
      }, wait);
      return;
    }

    const at = [drag.dx, drag.dy];
    const seq = ++drag.seq;
    drag.asking = true;
    drag.askedAt = Date.now();
    drag.asked = at;

    Promise.resolve(this.pushEvent("graph_drag", { ids: [drag.id], dx: at[0], dy: at[1], seq }))
      .then((reply) => this.routed(drag, reply, at))
      .catch(() => {})
      .finally(() => {
        drag.asking = false;
        if (this.drag === drag) this.ask();
      });
  },

  // The server's lines for the card at `at`: the base the stretch goes on from. An answer older
  // than one already drawn, or for a drag that ended, is dropped.
  routed(drag, reply, at) {
    if (this.drag !== drag || drag.pending || !reply?.routes || !(reply.seq > drag.applied)) return;
    drag.applied = reply.seq;

    for (const line of drag.lines) {
      const route = reply.routes[line.id];
      if (route) line.base = { points: route.points, at, label: route.label };
    }
    this.paint();
  },

  up(event) {
    const drag = this.drag;
    if (!drag || drag.pending) return;
    this.unlisten();

    if (!drag.moved) {
      this.drag = null;
      return;
    }

    const at = landed({
      x: drag.x,
      y: drag.y,
      dx: event.clientX - drag.startX,
      dy: event.clientY - drag.startY,
      zoom: drag.zoom,
    });

    drag.pending = true;
    drag.at = at;
    if (drag.timer) clearTimeout(drag.timer);
    this.swallow();

    Promise.resolve(this.pushEvent("graph_place", { id: drag.id, x: at.x, y: at.y }))
      .then((reply) => (reply?.ok === false ? this.putBack(drag) : this.finish(drag)))
      .catch(() => this.putBack(drag));
  },

  // The click a release makes is not a press on the card; one that never comes is not waited for.
  swallow() {
    this.swallowClick = true;
    setTimeout(() => {
      this.swallowClick = false;
    }, 0);
  },

  placedThere(drag) {
    const card = this.card(drag.id);
    return card && Number(card.dataset.x) === drag.at.x && Number(card.dataset.y) === drag.at.y;
  },

  // The server took the move, and its patch has drawn the card and its lines there.
  finish(drag = this.drag) {
    if (!drag || this.drag !== drag) return;
    this.drag = null;
    this.clearCards(drag);
  },

  // The server did not take the move, or never answered: the card and its lines go back.
  putBack(drag = this.drag) {
    if (!drag || this.drag !== drag) return;
    this.drag = null;
    this.clearCards(drag);

    for (const line of drag.lines) {
      this.el.querySelector(`path[data-edge="${CSS.escape(line.id)}"]`)?.setAttribute("d", line.d);
      const label = this.label(line.id);
      if (label && line.label) [label.style.left, label.style.top] = line.label;
    }
  },

  cancel() {
    const drag = this.drag;
    if (!drag || drag.pending) return;
    this.unlisten();
    if (drag.timer) clearTimeout(drag.timer);
    this.putBack(drag);
  },

  clearCards(drag) {
    for (const id of drag.cards) {
      const card = this.card(id);
      if (!card) continue;
      card.style.transform = "";
      delete card.dataset.dragging;
    }
  },

  unlisten() {
    window.removeEventListener("pointermove", this.onMove);
    window.removeEventListener("pointerup", this.onUp);
    window.removeEventListener("pointercancel", this.onCancel);
    window.removeEventListener("keydown", this.onKey);
  },

  // A LIBRARY ENTRY OR A NODE, DROPPED ON A CONTAINER.
  dragStart(event) {
    // A card being moved by its title is not also a node dragged by the browser: Chrome can start
    // one from the press, and would cancel the pointer the card follows.
    if (this.drag && !this.drag.pending) {
      event.preventDefault();
      return;
    }
    if (this.el.dataset.editable !== "true") return;
    const entry = event.target.closest && event.target.closest("[data-graph-entry]");
    const node = event.target.closest && event.target.closest("[data-graph-node]");

    if (entry) {
      event.dataTransfer.setData(ENTRY, entry.dataset.graphEntry);
      event.dataTransfer.effectAllowed = "copy";
    } else if (node && this.el.contains(node)) {
      event.dataTransfer.setData(NODE, node.dataset.graphNode);
      event.dataTransfer.effectAllowed = "move";
    }
  },

  dragOver(event) {
    const types = Array.from(event.dataTransfer?.types || []);
    if (!types.includes(ENTRY) && !types.includes(NODE)) return;
    const card = event.target.closest && event.target.closest("[data-card]");
    if (!card) return;

    event.preventDefault();
    if (this.over !== card) {
      this.clearDrop();
      this.over = card;
      card.dataset.dropTarget = "true";
    }
  },

  drop(event) {
    const card = event.target.closest && event.target.closest("[data-card]");
    const entry = event.dataTransfer?.getData(ENTRY);
    const node = event.dataTransfer?.getData(NODE);
    this.clearDrop();
    if (!card) return;

    event.preventDefault();
    if (entry) this.pushEvent("graph_drop", { entry, container: card.dataset.id });
    if (node) this.pushEvent("graph_move", { id: node, container: card.dataset.id });
  },

  clearDrop() {
    if (this.over) delete this.over.dataset.dropTarget;
    this.over = null;
  },

  fit() {
    const viewport = this.viewport();
    const stage = this.stage();
    if (!viewport || !stage) return;

    const zoom = fitZoom({
      w: Number(stage.dataset.w),
      h: Number(stage.dataset.h),
      vw: viewport.clientWidth,
      vh: viewport.clientHeight,
      min: Number(stage.dataset.min),
      max: Number(stage.dataset.max),
      step: Number(stage.dataset.step) || 10,
    });

    if (zoom !== null) this.pushEvent("graph_zoom", { zoom });
    viewport.scrollTo({ left: 0, top: 0 });
  },

  // THE MINIMAP: a press scrolls there, the frame shows what is in view.
  miniJump(event) {
    const map = event.target.closest && event.target.closest("[data-minimap]");
    const viewport = this.viewport();
    const stage = this.stage();
    if (!map || !viewport || !stage) return;

    const rect = map.getBoundingClientRect();
    const zoom = this.zoom();
    const fx = (event.clientX - rect.left) / rect.width;
    const fy = (event.clientY - rect.top) / rect.height;

    viewport.scrollTo({
      left: fx * Number(stage.dataset.w) * zoom - viewport.clientWidth / 2,
      top: fy * Number(stage.dataset.h) * zoom - viewport.clientHeight / 2,
      behavior: "smooth",
    });
  },

  paintFrame() {
    const frame = this.el.querySelector("[data-minimap-frame]");
    const viewport = this.viewport();
    const stage = this.stage();
    if (!frame || !viewport || !stage) return;

    const zoom = this.zoom();
    const w = Number(stage.dataset.w) * zoom;
    const h = Number(stage.dataset.h) * zoom;
    if (!(w > 0 && h > 0)) return;

    frame.style.left = `${(viewport.scrollLeft / w) * 100}%`;
    frame.style.top = `${(viewport.scrollTop / h) * 100}%`;
    frame.style.width = `${Math.min(100, (viewport.clientWidth / w) * 100)}%`;
    frame.style.height = `${Math.min(100, (viewport.clientHeight / h) * 100)}%`;
  },
};

export default PbGraph;
