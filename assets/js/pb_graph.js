// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S HANDS: what `Phoenix.LiveView.JS` cannot do on the graph canvas
// (`MishkaCmsBuilderWeb.Live.GraphCanvas`), because each of these follows the pointer between two
// events and a round trip per move would drag the card behind the mouse.
//
//   * A container is moved by its title. While the pointer is down the card follows it with a CSS
//     `transform` and the pipes joined to it are dimmed, since they still point at where it was; on
//     release the hook pushes `graph_place` ONCE with where it landed, in stage pixels (the
//     pointer's travel divided by the CSS zoom), and the server draws it there and routes its pipes
//     again. A press that did not travel is a click, and is left to `phx-click`.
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

const TRAVEL = 3;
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

  updated() {
    this.viewport()?.removeEventListener("scroll", this.onScroll);
    this.viewport()?.addEventListener("scroll", this.onScroll);
    this.paintFrame();
  },

  destroyed() {
    this.el.removeEventListener("pointerdown", this.onDown);
    this.el.removeEventListener("click", this.onClickCapture, true);
    document.removeEventListener("dragstart", this.onDragStart);
    this.el.removeEventListener("dragover", this.onDragOver);
    this.el.removeEventListener("drop", this.onDrop);
    document.removeEventListener("dragend", this.onDragEnd);
    this.el.removeEventListener("click", this.onMiniClick);
    window.removeEventListener("pointermove", this.onMove);
    window.removeEventListener("pointerup", this.onUp);
  },

  // THE CARD FOLLOWS, THE SERVER HEARS ONCE.
  down(event) {
    if (event.button !== 0 || this.el.dataset.editable !== "true") return;
    const grip = event.target.closest && event.target.closest("[data-grip]");
    const card = grip && grip.closest("[data-card]");
    if (!card || !this.el.contains(card)) return;

    this.drag = {
      card,
      id: card.dataset.id,
      x: Number(card.dataset.x),
      y: Number(card.dataset.y),
      startX: event.clientX,
      startY: event.clientY,
      zoom: this.zoom(),
      moved: false,
      pipes: this.el.querySelectorAll(
        `[data-from="${CSS.escape(card.dataset.id)}"], [data-to="${CSS.escape(card.dataset.id)}"]`,
      ),
    };

    window.addEventListener("pointermove", this.onMove);
    window.addEventListener("pointerup", this.onUp);
  },

  move(event) {
    const drag = this.drag;
    if (!drag) return;
    const dx = event.clientX - drag.startX;
    const dy = event.clientY - drag.startY;

    if (!drag.moved && Math.hypot(dx, dy) < TRAVEL) return;
    if (!drag.moved) {
      drag.moved = true;
      drag.card.dataset.dragging = "true";
      drag.pipes.forEach((pipe) => pipe.setAttribute("data-dimmed", "true"));
    }

    drag.card.style.transform = `translate(${dx / drag.zoom}px, ${dy / drag.zoom}px)`;
  },

  up(event) {
    const drag = this.drag;
    this.drag = null;
    window.removeEventListener("pointermove", this.onMove);
    window.removeEventListener("pointerup", this.onUp);
    if (!drag || !drag.moved) return;

    const at = landed({
      x: drag.x,
      y: drag.y,
      dx: event.clientX - drag.startX,
      dy: event.clientY - drag.startY,
      zoom: drag.zoom,
    });

    // Drawn where it landed until the server's answer redraws it there, so it does not jump back.
    drag.card.style.transform = "";
    drag.card.style.left = `${at.x}px`;
    drag.card.style.top = `${at.y}px`;
    delete drag.card.dataset.dragging;
    drag.pipes.forEach((pipe) => pipe.removeAttribute("data-dimmed"));
    this.swallowClick = true;

    this.pushEvent("graph_place", { id: drag.id, x: at.x, y: at.y });
  },

  // A LIBRARY ENTRY OR A NODE, DROPPED ON A CONTAINER.
  dragStart(event) {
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
