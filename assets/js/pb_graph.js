// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S HANDS: what `Phoenix.LiveView.JS` cannot do on the graph canvas
// (`MishkaCmsBuilderWeb.Live.GraphCanvas`), because each of these follows the pointer between two
// events and a round trip per move would drag the card behind the mouse.
//
//   * A container is moved by its title (its ⋮⋮ grip too, where a side port's press area lies
//     over it; a press within a port's dot draws a line) or by its bare frame. While the pointer is down the card, and every container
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
//   * A drag goes by the stage point under the pointer, not by the pointer's travel on the screen,
//     so a wheel, a pan or a zoom in the middle of it still lands the card under the pointer.
//     Within 40 px of the viewport's edge the viewport scrolls by itself, a little faster the
//     nearer the edge, and the stage grows to hold a card carried past its end, or left of or above
//     its zero point (`reach`), with the view still. The stage is never smaller than the viewport,
//     so all of it can be dropped on.
//   * A card held on another, or right against one, lands beside it: the server's answer to
//     `graph_drag` says where (`lands`), an outline shows the place while the card is held, and the
//     release puts it there. One let go before the answer came is told of in the canvas's note.
//   * While nothing can be changed (a try runs, an old version is shown, somebody else edits) a
//     press, a drag and an arrow key move nothing and say why in the canvas's note
//     (`data-note-watching`), with the button out of it when the page drew one.
//   * A dragged card snaps to guides: when one of its edges or its centre comes within the kind's
//     `snap guides` px of another card's, it lands on it and a guide line shows across both; an
//     axis with no guide snaps to the kind's `snap grid` when it has one. Alt held moves it freely.
//   * A line is dragged out of a card's port (a dot on its side, shown on hover): the hook asks
//     the server once which cards the kind would take it to (`graph_connect_start`), lights those
//     and dulls the rest, draws the line to the pointer, snaps it to a lit card within 24 px, and on
//     release over a card pushes `graph_connect` once; the server makes the edge, or says why not.
//     Let go on the bare stage, or Escape, and the line goes away with nothing made.
//   * While anything is carried, the drop pill beside the pointer says what letting go does
//     ("Add to Work", "Insert on this pipe", "Put inside Check", "Can't connect here: …"), from
//     the same target the release uses, and the target is marked: a ring on the port a line lands
//     on, an outline on a line a step goes onto, a tint on a group another goes into
//     (`./pb_graph/pill.js`).
//   * A container held for 400 ms over another container's body lights it, and a line across it
//     shows where among its steps and inner containers the dragged one lands; let go there and
//     the hook pushes `graph_nest` (with that `index`) instead of `graph_place`. A container inside another, dragged off
//     its parent, comes out onto the stage where it was let go (`graph_nest` with no container and
//     the place); let go over its own parent, it goes back.
//   * Shift-click (or ⌘-click, Ctrl-click) on a container's title or on a step, or on its row in
//     Layers, adds it to the parts chosen together or takes it away; a Shift-drag on the bare
//     stage (a box) chooses the containers on the stage it touches, or the steps it touches when
//     they all sit in one container. The browser keeps the set (the server's selection stays the
//     one last pressed). Dragging one of the containers moves them all, and the release pushes
//     `graph_place_many` once, one undo step; steps chosen stay where they are. ⌘G groups them
//     all (`graph_group` with `ids`). Delete with several chosen asks once, in the canvas's own
//     window (`data-graph-ask`, not the browser's), then pushes `graph_remove_many`.
//   * The arrow keys move the chosen container (or the containers chosen together) 8 px, 32 px
//     with Shift; its lines follow as in a drag, and once the keys rest for 500 ms the hook pushes
//     the place once, so a burst of presses is one undo step.
//   * A line is drawn, a chosen arrow's end carried and an arrow chosen with the keyboard alone
//     (`./pb_graph/wire.js`).
//   * A chosen arrow shows a handle on each end. Pressing one carries that end: the arrow is drawn
//     from its other end to the pointer, snaps to a card within 24 px, and on release over another
//     card the hook pushes `graph_reconnect` once (`id`, `end`, `to`); let go anywhere else, or
//     Escape, and it stays as it was.
//   * A node, or a library entry, is carried with the pointer (mouse, pen or a finger) to an exact
//     place among what a container holds (its nodes and the containers inside it), a line showing
//     where: `graph_move` or `graph_drop` with the container and the index (`./pb_graph/pieces.js`).
//   * A container the server just added, or added to (`pb:graph-reveal` with its id, or `selected`
//     for the one the change chose), is scrolled into view, the least scroll it takes.
//   * ⌘A (the host's `graph_select_all`, answered with `pb:graph-choose`) chooses every container
//     on the stage, as a Shift-drag box would.
//   * Quick add (`./pb_graph/quick.js`), the right-press menu and the clipboard
//     (`./pb_graph/menu.js`), the grouping keys ⌘G, ⇧⌘G, Enter, Shift+Enter and F2
//     (`./pb_graph/keys.js`), the Layers tree's hands (`./pb_graph/tree.js`) and a line's route
//     set by hand, its bend dragged and its ends carried to another port (`./pb_graph/reroute.js`),
//     are mixed in.
//   * "Fit" asks for the zoom at which the whole stage fits the viewport: only the browser knows the
//     viewport's size, so the server sends `pb:graph-fit` and the hook answers `graph_zoom` with
//     the percent, inside the stage's `data-min`..`data-max`. A fit the person asked for (`say`)
//     goes as far out as it takes to show them all, and only where the smallest zoom cannot does
//     the canvas's note say that some are off screen (`data-note-fit-least`). One that comes by
//     itself (the page opened, a tidy up) never goes below `FIT_LEAST`, where the cards can still
//     be read: a stage that does not fit then opens on its first cards and the view scrolls.
//   * A press or a drag in the minimap scrolls the viewport there, live, and the minimap's frame
//     shows what is in view as the view pans and zooms.
//   * The stage sits in one view of air on every side (`data-graph-air`, padded by the viewport's
//     own size in CSS), so the view pans any way, past the content, and opens on all of it, zoomed
//     out as far as that takes when it does not fit the view at the zoom it had. The
//     bare stage is dragged to pan, by mouse, pen or one finger; Space held, or the middle button,
//     pans from anywhere, over a card too (a page that names `data-pan-event` is pushed that event
//     once per drag of the stage or the minimap); a plain wheel or two fingers on a trackpad scroll it.
//     Ctrl or ⌘ with the wheel, a trackpad's pinch (which the browser sends as such a wheel) and
//     two fingers zoom about the pointer: the stage's zoom changes at once on the page, the scroll
//     keeps the point under the pointer where it was, and once the wheel rests the hook pushes
//     `graph_zoom` with the percent, so the server draws the same; a patch that comes before then
//     keeps the zoom the hook set.
//   * "Fit" (⇧1, or `pb:graph-fit`) zooms and scrolls so every card fits the view; ⇧2 does the same
//     for the containers chosen, or the one selected.
//
// Pure geometry is exported so it can be tested without a page.

import { Keys, modalOpen } from "./pb_graph/keys.js";
import { Pill } from "./pb_graph/pill.js";
import { Menu } from "./pb_graph/menu.js";
import { Pieces } from "./pb_graph/pieces.js";
import { Quick } from "./pb_graph/quick.js";
import { Reroute } from "./pb_graph/reroute.js";
import { Tree } from "./pb_graph/tree.js";
import { Wire } from "./pb_graph/wire.js";
import {
  fitZoom,
  labelAt,
  landed,
  pathOf,
  readPoints,
  stretch,
  wheelZoom,
  zoomAbout,
  zoomIn,
  edgeSpeed,
  snapTo,
  portPoint,
  sideFacing,
  connectPath,
  nearestCard,
  cardAt,
  dropIndex,
  boxOf,
  centreOn,
  miniScroll,
  frameOf,
  nearestEdge,
  nearestPort,
  bendLeg,
  bendPoints,
  revealScroll,
} from "./pb_graph/geometry.js";

export {
  nearestPort,
  bendLeg,
  bendPoints,
  revealScroll,
  nearestEdge,
  boxOf,
  centreOn,
  miniScroll,
  frameOf,
  cardAt,
  dropIndex,
  connectPath,
  nearestCard,
  portPoint,
  sideFacing,
  snapTo,
  edgeSpeed,
  fitZoom,
  labelAt,
  landed,
  pathOf,
  readPoints,
  stretch,
  wheelZoom,
  zoomAbout,
  zoomIn,
};

const TRAVEL = 3;

// Whether the client point is inside `rect`.
function inside(rect, cx, cy) {
  return cx >= rect.left && cx <= rect.right && cy >= rect.top && cy <= rect.bottom;
}

// Marks the edge the viewport scrolls towards (`data-edge`: left, right, top or bottom) and whether
// a library entry still waits there (`data-edge-wait`); none when both speeds are 0.
function edgeShown(viewport, sx, sy, waiting) {
  const edge = sx < 0 ? "left" : sx > 0 ? "right" : sy < 0 ? "top" : sy > 0 ? "bottom" : null;
  if (edge) viewport.dataset.edge = edge;
  else delete viewport.dataset.edge;
  if (waiting) viewport.dataset.edgeWait = "";
  else delete viewport.dataset.edgeWait;
}
const ASK_EVERY = 50;
const ZOOM_REST = 150;
const EDGE_ZONE = 40;
const EDGE_SPEED = 12;
// How long a library entry is held inside the viewport's edge zone before the viewport scrolls, in
// ms: one carried out of the library crosses the left edge on its way in. Once it has been inside,
// past the edge zone, every edge scrolls at once, as for any other drag.
const ENTRY_EDGE_WAIT = 2000;
const ROOM = 160;
// The stage px the stage reaches past a card left of or above its zero point, as the server draws it.
const EDGE = 8;
// The screen px kept round the cards a fit shows.
const FIT_PAD = 32;
// The smallest zoom a fit nobody asked for goes to, in percent, the core's default smallest zoom:
// below it a card's words cannot be read, so a stage bigger than the view is shown at it and the
// view scrolls.
const FIT_LEAST = 60;

// How far past the size the server drew a drag may grow the stage, in stage px: the viewport's
// own scrolling stops there, so a card held at the edge does not run off for ever.
const GROW_MAX = 1600;
const CONNECT_SNAP = 24;
const NEST_HOLD = 400;
// How far a guide line reaches past the two cards it lines up, so it shows between and beyond them.
const GUIDE_REACH = 24;
const NUDGE_REST = 500;
const NUDGE = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
// How long the canvas's note on a move that did nothing stays.
const NOTE_FOR = 5000;

// How long a pressed card stands for the chosen one while the server has not marked it.
const PRESSED_FOR = 3000;

// How near, in screen px, a press must be to a chosen arrow's end to carry it.
const HANDLE_REACH = 14;
// How near, in screen px, a press must be to the ring on a line's end to carry that end.
const DOT_REACH = 7;
// How near, in screen px, a carried end must come to a port to land on it.
const PORT_REACH = 28;

// What a press on the stage lands on that is not the bare stage, so it does not pan.
const FOREGROUND =
  "[data-card], [data-port], [data-edge-end], [data-label-for], [data-edge-hit], [data-edge-plus], button, a, input, textarea, select";

// A press that adds to the parts chosen together, or takes one away: Shift, ⌘ or Ctrl held.
const adding = (event) => event.shiftKey || event.metaKey || event.ctrlKey;

const touches = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;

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
        return;
      }
      this.choose(event);
    };
    this.chosen = new Set();
    this.onMarqueeMove = (event) => this.marqueeMove(event);
    this.onMarqueeUp = (event) => this.marqueeUp(event);
    this.onDeleteKey = (event) => modalOpen() || this.deleteChosen(event);
    this.onNudgeKey = (event) => modalOpen() || this.nudge(event);
    this.onDragStart = (event) => this.dragStart(event);
    this.onSelectStart = (event) => {
      if (this.drag || this.pan || this.marquee || this.connecting || this.piece)
        event.preventDefault();
    };
    this.onScroll = () => {
      this.paintFrame();
      if (this.drag?.moved && !this.drag.pending) this.dragTo(this.drag);
    };
    this.onResize = () => this.resized();
    this.onMiniDown = (event) => this.miniDown(event);
    this.onMiniMove = (event) => this.miniMove(event);
    this.onMiniUp = () => this.miniUp();
    this.onSpace = (event) => (event.type === "keydown" && modalOpen()) || this.space(event);
    this.onFitKey = (event) => modalOpen() || this.fitKey(event);
    this.onWheel = (event) => this.wheel(event);
    this.onActed = () => this.acted();
    this.onPanMove = (event) => this.panMove(event);
    this.onPanUp = (event) => this.panUp(event);
    this.onPieceMove = (event) => this.pieceMove(event);
    this.onPieceUp = (event) => this.pieceUp(event);
    this.onPieceCancel = () => this.endPiece();
    this.onPieceKey = (event) => event.key === "Escape" && this.endPiece();
    this.onDocDown = (event) => {
      this.tabbing = false;
      const entry = event.target.closest && event.target.closest("[data-graph-entry]");
      if (entry && this.el.dataset.editable !== "true") this.watchDown(event);
      else if (entry && entry.getAttribute("draggable") !== "false")
        this.pieceDown(event, entry, "entry");
      else if (entry) this.pressOnlyDown(event, entry);
      else this.treeDown(event);
    };
    this.onTreeMove = (event) => this.treeMove(event);
    this.onTreeUp = (event) => this.treeUp(event);
    this.onTreeCancel = () => this.endTree();
    this.onTreeKeyCancel = (event) => {
      if (event.key === "Escape" && this.treeDrag) {
        event.stopPropagation();
        this.endTree();
      }
    };
    this.onDocClick = (event) => this.treeClick(event);
    this.onDocDouble = (event) => {
      if (event.target.closest?.("[data-tree-row]")) this.treeDouble(event);
      else if (this.el.contains(event.target)) this.quickDouble(event);
    };
    this.onDocKey = (event) => modalOpen() || this.treeKey(event);
    this.onHoverOver = (event) => this.hoverOver(event);
    this.onHoverOut = (event) => this.hoverOut(event);
    this.onHoverFocus = (event) => this.hoverFocus(event);
    this.onHoverBlur = (event) => this.hoverBlur(event);
    this.onHoverAway = () => this.hoverAway();
    this.onPatched = () => {
      if (this.hoverPointed || this.hoverFocused) this.hoverPaint();
    };
    this.onQuickAway = (event) => this.quickAway(event);
    this.onMenuAway = (event) => this.menuAway(event);
    this.onMenuKey = (event) => this.menuKey(event);
    this.onContext = (event) => this.contextOpen(event);
    this.onPlusClick = (event) =>
      this.badgeMenu(event) || this.lineMenu(event) || this.quickPlus(event);
    this.onHold = (event) => this.holdDown(event);
    this.onPlusKey = (event) => {
      if ((event.key === "Enter" || event.key === " ") && event.target.closest?.("[data-edge-plus]"))
        this.quickPlus(event);
    };
    this.onTabKey = (event) => modalOpen() || this.quickTab(event);
    this.onClipKey = (event) => modalOpen() || this.clipKey(event);
    this.onTrack = (event) => {
      this.lastPointer = [event.clientX, event.clientY];
    };
    this.onConnectMove = (event) => this.connectMove(event);
    this.onConnectUp = (event) => this.connectUp(event);
    this.onConnectCancel = () => this.endConnect();
    this.onConnectKey = (event) => event.key === "Escape" && this.endConnect();
    this.onWireKey = (event) => modalOpen() || this.wireKey(event);
    this.onWireAway = () => this.wireAway();
    this.onRename = (event) => this.renameFrom(event);
    this.onGroupKey = (event) => modalOpen() || this.groupKey(event);

    this.el.addEventListener("pointerdown", this.onDown);
    window.addEventListener("keydown", this.onWireKey, true);
    document.addEventListener("pointerdown", this.onWireAway, true);
    window.addEventListener("keydown", this.onDeleteKey, true);
    window.addEventListener("keydown", this.onNudgeKey);
    window.addEventListener("keydown", this.onGroupKey);
    this.el.addEventListener("click", this.onClickCapture, true);
    document.addEventListener("dragstart", this.onDragStart);
    document.addEventListener("selectstart", this.onSelectStart);
    document.addEventListener("pointerdown", this.onDocDown);
    this.el.addEventListener("pointerdown", this.onMiniDown);
    this.el.addEventListener("wheel", this.onWheel, { passive: false });
    this.viewport()?.addEventListener("scroll", this.onScroll);
    window.addEventListener("resize", this.onResize);
    if (typeof ResizeObserver !== "undefined" && this.viewport()) {
      this.sized = new ResizeObserver(() => this.resized());
      this.sized.observe(this.viewport());
    }
    window.addEventListener("keydown", this.onSpace);
    window.addEventListener("keyup", this.onSpace);
    window.addEventListener("keydown", this.onFitKey);
    window.addEventListener("keydown", this.onTabKey);
    window.addEventListener("keydown", this.onClipKey, true);
    document.addEventListener("click", this.onDocClick);
    document.addEventListener("dblclick", this.onDocDouble);
    document.addEventListener("keydown", this.onDocKey);
    document.addEventListener("pointerover", this.onHoverOver);
    document.addEventListener("pointerout", this.onHoverOut);
    document.addEventListener("focusin", this.onHoverFocus);
    document.addEventListener("focusout", this.onHoverBlur);
    document.addEventListener("phx:update", this.onPatched);
    window.addEventListener("blur", this.onHoverAway);
    document.addEventListener("contextmenu", this.onContext);
    this.el.addEventListener("click", this.onPlusClick, true);
    this.el.addEventListener("pointerdown", this.onHold);
    this.el.addEventListener("keydown", this.onPlusKey);
    this.el.addEventListener("pointermove", this.onTrack);
    window.addEventListener("pb:graph-rename", this.onRename);

    this.handleEvent("pb:graph-fit", ({ ids, say } = {}) => {
      this.acted();
      this.fit(ids, { say: say === true });
    });
    this.handleEvent("pb:graph-choose", ({ ids }) => {
      this.chosen = new Set(ids || []);
      this.paintChosen();
    });
    this.handleEvent("pb:graph-tree-reveal", ({ id }) => this.treeReveal(id));
    this.handleEvent("pb:graph-line-menu", ({ id, fresh }) =>
      this.lineMenuAt(id, undefined, fresh === true),
    );
    this.handleEvent("pb:graph-reveal", ({ id, selected }) =>
      this.reveal(selected ? this.selectedCard() : id),
    );
    this.fill();
    this.opening = true;
    for (const name of ["pointerdown", "keydown", "wheel"])
      window.addEventListener(name, this.onActed, true);
    this.open();
    this.paintFrame();
  },

  // The person pressed, typed or scrolled somewhere on the page: the view is theirs from now on,
  // and a resize no longer opens it again on the cards.
  acted() {
    this.opening = false;
    for (const name of ["pointerdown", "keydown", "wheel"])
      window.removeEventListener(name, this.onActed, true);
  },

  // Where the view stands before a patch, for `updated()` to keep it there.
  beforeUpdate() {
    this.stood = this.standing();
  },

  // A patch redraws the cards and lines as the server holds them; a drag going on, or one waiting
  // for its answer, is drawn again over it.
  updated() {
    this.caughtUp();
    this.viewport()?.removeEventListener("scroll", this.onScroll);
    this.viewport()?.addEventListener("scroll", this.onScroll);
    this.keepZoom();
    this.keepStill(this.stood);
    this.fill();
    this.paintFrame();
    this.paintChosen();

    const drag = this.drag;
    if (drag?.pending && this.placedThere(drag)) this.finish();
    else if (drag?.moved) this.paint();
  },

  destroyed() {
    this.acted();
    this.el.removeEventListener("pointerdown", this.onDown);
    window.removeEventListener("keydown", this.onWireKey, true);
    document.removeEventListener("pointerdown", this.onWireAway, true);
    window.removeEventListener("keydown", this.onDeleteKey, true);
    window.removeEventListener("keydown", this.onNudgeKey);
    window.removeEventListener("keydown", this.onGroupKey);
    clearTimeout(this.drag?.rest);
    this.endMarquee();
    this.el.removeEventListener("click", this.onClickCapture, true);
    document.removeEventListener("dragstart", this.onDragStart);
    document.removeEventListener("selectstart", this.onSelectStart);
    document.removeEventListener("pointerdown", this.onDocDown);
    this.endPiece();
    this.el.removeEventListener("pointerdown", this.onMiniDown);
    this.miniUp();
    this.el.removeEventListener("wheel", this.onWheel);
    window.removeEventListener("resize", this.onResize);
    this.sized?.disconnect();
    window.removeEventListener("keydown", this.onSpace);
    window.removeEventListener("keyup", this.onSpace);
    window.removeEventListener("keydown", this.onFitKey);
    window.removeEventListener("keydown", this.onTabKey);
    window.removeEventListener("keydown", this.onClipKey, true);
    document.removeEventListener("click", this.onDocClick);
    document.removeEventListener("dblclick", this.onDocDouble);
    document.removeEventListener("keydown", this.onDocKey);
    document.removeEventListener("pointerover", this.onHoverOver);
    document.removeEventListener("pointerout", this.onHoverOut);
    document.removeEventListener("focusin", this.onHoverFocus);
    document.removeEventListener("focusout", this.onHoverBlur);
    document.removeEventListener("phx:update", this.onPatched);
    window.removeEventListener("blur", this.onHoverAway);
    document.removeEventListener("contextmenu", this.onContext);
    this.el.removeEventListener("click", this.onPlusClick, true);
    this.el.removeEventListener("keydown", this.onPlusKey);
    this.el.removeEventListener("pointerdown", this.onHold);
    this.holdEnd();
    this.el.removeEventListener("pointermove", this.onTrack);
    window.removeEventListener("pb:graph-rename", this.onRename);
    this.closeQuick();
    this.closeMenu();
    this.closeAskFirst();
    this.endTree();
    this.hoverEnd();
    if (this.drag?.scrolling) cancelAnimationFrame(this.drag.scrolling);
    this.unlisten();
    this.unlistenPan();
    this.endConnect();
    this.endBend(true);
    clearTimeout(this.zoomTimer);
    if (this.drag?.timer) clearTimeout(this.drag.timer);
    this.drag = null;
  },

  // THE CARD FOLLOWS, ITS LINES STRETCH, THE SERVER ROUTES THEM AS IT GOES AND PLACES IT ONCE.
  // A drag whose release never came (let go outside the window) is put back before a new one.
  down(event) {
    const bend = event.target.closest && event.target.closest("[data-edge-bend]");
    if (bend && this.el.dataset.editable === "true") return this.bendDown(event, bend);
    const handle =
      (event.target.closest && event.target.closest("[data-edge-end]")) || this.endNear(event);
    const start = handle && this.startPort(handle);
    if (start && this.el.dataset.editable === "true") return this.connectDown(event, start);
    if (handle && this.el.dataset.editable === "true") return this.reconnectDown(event, handle);
    const port = event.target.closest && event.target.closest("[data-port]");
    const under = port && this.gripUnder(event, port);
    if (port && !under && this.el.dataset.editable === "true") return this.connectDown(event, port);
    if (port && !under && event.button === 0) return void this.watching();
    if (this.panAnywhere(event)) return this.panDown(event);
    const node = event.target.closest && event.target.closest("[data-graph-node]");
    if (node) return this.pieceDown(event, node, "node");
    if (this.background(event) && event.shiftKey && this.el.dataset.editable === "true")
      return this.marqueeDown(event);
    if (this.background(event)) return this.panDown(event);
    const pressed =
      (event.target.closest && event.target.closest("[data-grip]")) || under || this.bareCard(event);
    if (pressed && event.button === 0 && this.el.dataset.editable !== "true")
      return void this.watching();
    if (event.button !== 0 || this.el.dataset.editable !== "true" || this.drag?.pending) return;
    const grip = pressed;
    const card = grip && grip.closest("[data-card]");
    if (!card || !this.el.contains(card)) return;

    this.cancel();

    const id = card.dataset.id;
    const cards = this.chosenCards();
    const ids = this.chosen.has(id) && cards.length > 1 ? cards : [id];
    this.drag = this.dragState(card, ids, event.clientX, event.clientY);

    window.addEventListener("pointermove", this.onMove);
    window.addEventListener("pointerup", this.onUp);
    window.addEventListener("pointercancel", this.onCancel);
    window.addEventListener("keydown", this.onKey);
  },

  // A card's grip under a press on one of its ports, away from the port's dot: a side port's press
  // area reaches over the title's edge (the ⋮⋮ grip), and a press there moves the card, as one a
  // little further in does.
  gripUnder(event, port) {
    const card = port.closest("[data-card]");
    const grip = card?.querySelector(":scope > [data-grip]");
    const dot = port.querySelector("[data-port-dot]") || port;
    if (!grip) return null;
    const area = grip.getBoundingClientRect();
    const ring = dot.getBoundingClientRect();
    const inside =
      event.clientX >= area.left &&
      event.clientX <= area.right &&
      event.clientY >= area.top &&
      event.clientY <= area.bottom;
    const fromDot = Math.hypot(
      event.clientX - (ring.left + ring.width / 2),
      event.clientY - (ring.top + ring.height / 2),
    );
    return inside && fromDot > DOT_REACH ? grip : null;
  },

  // A press on a card's own frame (its edge, the room between its rows) moves it, as its title does.
  bareCard(event) {
    const card = event.target.closest && event.target.closest("[data-card]");
    if (!card || event.target !== card || card.dataset.parent) return null;
    return card.querySelector(":scope > [data-grip]");
  },

  // A chosen arrow's end handle within HANDLE_REACH screen px of the press, whatever lies over it:
  // a card's port sits on the same point, and the end must win, or a press meant to carry the end
  // draws a new line instead.
  endNear(event) {
    const handles = this.el.querySelectorAll("[data-edge-end]");
    const at = this.stagePoint(event.clientX, event.clientY);
    const reach = HANDLE_REACH / this.zoom();
    for (const handle of handles) {
      const dx = Number(handle.getAttribute("cx")) - at.x;
      const dy = Number(handle.getAttribute("cy")) - at.y;
      if (Math.hypot(dx, dy) <= reach) return handle;
    }
    if (event.shiftKey || event.button !== 0) return null;
    return this.dotNear(at, DOT_REACH / this.zoom());
  },

  // A drag of the containers `ids` by the card `card`'s title, pressed at `clientX`, `clientY`:
  // every container inside them moves along, and every line joined to any of them stretches.
  dragState(card, ids, clientX, clientY) {
    const cards = [...new Set(ids.flatMap((one) => this.carried(one)))];
    const ends = new Set(cards);
    for (const id of cards) {
      const section = this.card(id);
      const nodes = section ? section.querySelectorAll("[data-graph-node]") : [];
      nodes.forEach((node) => ends.add(node.dataset.graphNode));
    }

    return {
      id: card.dataset.id,
      ids,
      parent: card.dataset.parent || null,
      hover: null,
      nest: null,
      nestTimer: null,
      cards,
      x: Number(card.dataset.x),
      y: Number(card.dataset.y),
      startX: clientX,
      startY: clientY,
      client: [clientX, clientY],
      start: this.stagePoint(clientX, clientY),
      size: this.box(card),
      others: this.others(cards),
      free: false,
      moved: false,
      pending: false,
      dx: 0,
      dy: 0,
      lines: this.lines(ends),
      seq: 0,
      applied: 0,
      lands: {},
      sent: [],
      asking: false,
      askedAt: 0,
      asked: [0, 0],
      timer: null,
    };
  },

  carried(id) {
    const ids = [id];
    for (let i = 0; i < ids.length; i++) {
      this.el
        .querySelectorAll(`[data-card][data-parent="${CSS.escape(ids[i])}"]`)
        .forEach((inner) => ids.includes(inner.dataset.id) || ids.push(inner.dataset.id));
    }
    return ids;
  },

  // A card's box on the stage, in stage pixels, as the server placed and sized it.
  box(card) {
    return {
      x: Number(card.dataset.x),
      y: Number(card.dataset.y),
      w: Number.parseFloat(card.style.width) || 0,
      h: Number.parseFloat(card.style.height) || 0,
    };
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

  // The wide, unseen line a press chooses an edge by.
  hit(id) {
    return this.el.querySelector(`path[data-edge-hit="${CSS.escape(id)}"]`);
  },

  label(id) {
    return this.el.querySelector(`[data-label-for="${CSS.escape(id)}"]`);
  },

  // The ringed ports at a line's two ends (a kind with `ends: :dots`) follow the line's points.
  placeDots(id, points) {
    if (points.length < 2) return;
    const ends = { from: points[0], to: points[points.length - 1] };
    this.el.querySelectorAll(`[data-edge-dot="${CSS.escape(id)}"]`).forEach((dot) => {
      const [x, y] = ends[dot.dataset.dotEnd] || [];
      if (x === undefined) return;
      dot.setAttribute("cx", x);
      dot.setAttribute("cy", y);
    });
  },

  move(event) {
    const drag = this.drag;
    if (!drag || drag.pending) return;
    drag.client = [event.clientX, event.clientY];
    drag.free = event.altKey;
    this.dragTo(drag);
    if (drag.moved) this.edgeScroll(drag, () => this.dragTo(drag));
  },

  // The drag at the stage point now under the pointer: what the pointer travelled, the scroll and
  // the zoom since the press all count.
  dragTo(drag) {
    if (drag.nudging) return;
    const [cx, cy] = drag.client;
    if (!drag.moved && Math.hypot(cx - drag.startX, cy - drag.startY) < TRAVEL) return;
    drag.moved = true;

    const point = this.stagePoint(cx, cy);
    const dx = point.x - drag.start.x;
    const dy = point.y - drag.start.y;
    const snap = this.snap(drag, dx, dy);
    drag.dx = Math.round(dx + snap.dx);
    drag.dy = Math.round(dy + snap.dy);
    this.drawGuides(snap.guides);
    this.hold(drag, point);
    this.nestLine(drag, point);
    this.sayDrag(drag);

    this.paint();
    this.ask();
  },

  // The container under the pointer, not one the drag carries: held there for NEST_HOLD ms, it is
  // lit as the one the dragged container would go into.
  hold(drag, point) {
    if (drag.ids.length > 1) return;
    const boxes = this.cardBoxes();
    for (const id of drag.cards) delete boxes[id];
    const over = cardAt({ at: point, boxes });
    if (over === drag.hover) return;

    clearTimeout(drag.nestTimer);
    if (drag.nest) {
      delete this.card(drag.nest)?.dataset.nestTarget;
      this.drawInsert(null);
    }
    drag.hover = over;
    drag.nest = null;
    drag.nestIndex = null;
    if (!over || over === drag.parent) return;
    this.askNestable(drag);

    drag.nestTimer = setTimeout(() => {
      if (this.drag !== drag || drag.pending || drag.hover !== over) return;
      if (drag.nestable && !drag.nestable.has(over)) return;
      drag.nest = over;
      const card = this.card(over);
      if (card) card.dataset.nestTarget = "true";
      this.nestLine(drag, this.stagePoint(...drag.client));
      this.sayDrag(drag);
    }, NEST_HOLD);
  },

  // What the release does with one container, in the drop pill (`./pb_graph/pill.js`): into the one
  // lit, onto the outline drawn beside a card it is held too near, or out of its parent onto the
  // stage; a plain move says nothing.
  sayDrag(drag) {
    let text = null;
    if (drag.ids.length === 1 && drag.nest)
      text = this.said("nest", { name: this.partName(drag.nest) });
    else if (this.landsElsewhere(drag)) text = this.said("lands");
    else if (drag.ids.length === 1 && drag.parent && drag.hover !== drag.parent)
      text = this.said("out");
    this.pill(drag.client, text);
  },

  // While a container is lit as the one the dragged one goes into, a line across it shows the
  // place among what it holds where the dragged one lands (`nestIndex`, sent with `graph_nest`).
  nestLine(drag, point) {
    if (!drag.nest) return;
    const piece = { kind: "container", id: drag.id };
    drag.nestIndex = this.indexIn(drag.nest, point.y, piece);
    this.drawInsert(drag.nest, drag.nestIndex, piece);
  },

  // Which containers the dragged one may go into, asked of the server once a drag: until it
  // answers any is lit; after, only those, so a refused drop is never offered.
  askNestable(drag) {
    if (drag.askedNest) return;
    drag.askedNest = true;
    Promise.resolve(this.pushEvent("graph_nest_targets", { id: drag.id }))
      .then((reply) => {
        if (Array.isArray(reply?.targets)) drag.nestable = new Set(reply.targets);
      })
      .catch(() => {});
  },

  // Where the guides and the grid the kind names put the dragged card moved by `dx`, `dy`.
  snap(drag, dx, dy) {
    const near = Number(this.el.dataset.snapGuides) || 0;
    const grid = Number(this.el.dataset.snapGrid) || 0;
    if (drag.free || (near === 0 && grid === 0)) return { dx: 0, dy: 0, guides: [] };

    const box = { ...drag.size, x: drag.x + dx, y: drag.y + dy };
    return snapTo({ box, others: drag.others, near, grid });
  },

  others(cards) {
    return Array.from(this.el.querySelectorAll("[data-card]"))
      .filter((card) => !cards.includes(card.dataset.id))
      .map((card) => this.box(card));
  },

  drawGuides(guides) {
    const stage = this.stage();
    if (!stage) return;
    stage.querySelectorAll("[data-graph-guide]").forEach((line) => line.remove());

    for (const guide of guides) {
      const line = document.createElement("div");
      line.dataset.graphGuide = guide.axis;
      const along = guide.axis === "x";
      Object.assign(line.style, {
        position: "absolute",
        pointerEvents: "none",
        zIndex: "30",
        background: "var(--pb-focus, #4f4bcc)",
        left: `${along ? guide.at : guide.from - GUIDE_REACH}px`,
        top: `${along ? guide.from - GUIDE_REACH : guide.at}px`,
        width: along ? "1px" : `${guide.to - guide.from + 2 * GUIDE_REACH}px`,
        height: along ? `${guide.to - guide.from + 2 * GUIDE_REACH}px` : "1px",
      });
      stage.appendChild(line);
    }
  },

  stagePoint(clientX, clientY) {
    const stage = this.stage();
    const rect = stage ? stage.getBoundingClientRect() : { left: 0, top: 0 };
    const zoom = this.zoom();
    return { x: (clientX - rect.left) / zoom, y: (clientY - rect.top) / zoom };
  },

  // Near the viewport's edge the viewport scrolls, once a frame, while the pointer stays there:
  // `state.client` is where the pointer is, `again` draws what follows it once more, and the loop
  // stops when `state` is no longer the pointer's. A library entry scrolls it only from inside
  // the viewport, once held in the edge zone for ENTRY_EDGE_WAIT ms (`edgeHeld`), until it has
  // been out on the canvas. The viewport's `data-edge` names the edge it scrolls towards and
  // `data-edge-wait` says the entry still waits there, so the canvas can show it.
  edgeScroll(state, again) {
    if (state.scrolling) return;
    const step = (time) => {
      state.scrolling = null;
      const viewport = this.viewport();
      if (!viewport || !this.following(state)) {
        if (viewport) edgeShown(viewport, 0, 0, false);
        return;
      }

      const rect = viewport.getBoundingClientRect();
      const [cx, cy] = state.client;
      const edge = { zone: EDGE_ZONE, speed: EDGE_SPEED };
      const sx = edgeSpeed({ at: cx, from: rect.left, to: rect.right, ...edge });
      const sy = edgeSpeed({ at: cy, from: rect.top, to: rect.bottom, ...edge });
      if (sx === 0 && sy === 0) {
        if (inside(rect, cx, cy)) state.edgeFree = true;
        state.edgeSince = null;
        edgeShown(viewport, 0, 0, false);
        return;
      }
      if (state.kind === "entry" && !this.edgeHeld(state, rect, cx, cy, time)) {
        edgeShown(viewport, sx, sy, inside(rect, cx, cy));
        state.scrolling = requestAnimationFrame(step);
        return;
      }

      edgeShown(viewport, sx, sy, false);
      viewport.scrollLeft += sx;
      viewport.scrollTop += sy;
      again();
      state.scrolling = requestAnimationFrame(step);
    };
    state.scrolling = requestAnimationFrame(step);
  },

  // Whether a library entry has been held inside the viewport's edge zone long enough to scroll
  // it; over the library, outside the viewport, it never has. One that has been out on the canvas
  // scrolls at once.
  edgeHeld(state, rect, cx, cy, time) {
    if (!inside(rect, cx, cy)) {
      state.edgeSince = null;
      return false;
    }
    if (state.edgeFree) return true;
    state.edgeSince ??= time;
    return time - state.edgeSince >= ENTRY_EDGE_WAIT;
  },

  following(state) {
    if (this.connecting === state) return true;
    if (this.piece === state) return state.moved;
    return this.drag === state && state.moved && !state.pending;
  },

  // The stage is at least as large as the viewport, and as large as a card carried past its end.
  fill() {
    const viewport = this.viewport();
    const stage = this.stage();
    if (!viewport || !stage) return;
    const zoom = this.zoom();
    const keep = this.keep || { w: 0, h: 0 };
    stage.style.minWidth = `${Math.max(Math.ceil(viewport.clientWidth / zoom), keep.w)}px`;
    stage.style.minHeight = `${Math.max(Math.ceil(viewport.clientHeight / zoom), keep.h)}px`;
  },

  // After a drag the stage goes back to the size the server drew, but never smaller than what is
  // in view: a stage that grew under a card and was scrolled keeps that room, so the browser does
  // not clamp the scroll and the card stays under the pointer.
  shrink() {
    const stage = this.stage();
    if (!stage) return;
    const viewport = this.viewport();
    if (viewport) {
      const zoom = this.zoom();
      this.keep = {
        w: Math.ceil((viewport.scrollLeft + viewport.clientWidth) / zoom),
        h: Math.ceil((viewport.scrollTop + viewport.clientHeight) / zoom),
      };
      this.fill();
    }
    this.keepStill();
    stage.style.width = `${stage.dataset.w}px`;
    stage.style.height = `${stage.dataset.h}px`;
    stage.querySelector("svg")?.setAttribute("width", stage.dataset.w);
    stage.querySelector("svg")?.setAttribute("height", stage.dataset.h);
  },

  // HOW FAR THE STAGE REACHES LEFT OF AND ABOVE ITS ZERO POINT, in stage px: its left and top
  // margins, so a card at -300 has stage under it and every place stays counted from zero. The
  // server draws what the cards need (`data-left`, `data-top`); a card carried further takes the
  // stage with it. Whatever the reach does, the scroll moves with it and the view stays still.
  reach() {
    const style = this.stage()?.style;
    return [Number.parseFloat(style?.marginLeft) || 0, Number.parseFloat(style?.marginTop) || 0];
  },

  drawnReach() {
    const data = this.stage()?.dataset || {};
    return [Number(data.left) || 0, Number(data.top) || 0];
  },

  standing() {
    const viewport = this.viewport();
    return { reach: this.reach(), scroll: [viewport?.scrollLeft || 0, viewport?.scrollTop || 0] };
  },

  reachTo([left, top], { reach, scroll } = this.standing()) {
    const stage = this.stage();
    const viewport = this.viewport();
    const zoom = this.zoom();
    const by = [(left - reach[0]) * zoom, (top - reach[1]) * zoom];
    stage.style.marginLeft = `${left}px`;
    stage.style.marginTop = `${top}px`;
    if (!viewport) return;
    const stands = viewport.scrollLeft === scroll[0] && viewport.scrollTop === scroll[1];
    if (by[0] === 0 && by[1] === 0 && stands) return;
    viewport.scrollLeft = scroll[0] + by[0];
    viewport.scrollTop = scroll[1] + by[1];
    if (this.pan?.scroll) this.pan.scroll = [this.pan.scroll[0] + by[0], this.pan.scroll[1] + by[1]];
  },

  // The stage back at the reach the server drew, seen from where the view `stood`: what of the
  // room is in view or before it is kept, since a view cannot scroll to before its start.
  keepStill(stood = this.standing()) {
    if (!this.stage()) return;
    const zoom = this.zoom();
    const kept = (drawn, axis) =>
      Math.max(drawn, Math.ceil(stood.reach[axis] - stood.scroll[axis] / zoom));
    this.reachTo(this.drawnReach().map(kept), stood);
  },

  grow(drag) {
    const stage = this.stage();
    if (!stage) return;
    let w = Number(stage.dataset.w) || 0;
    let h = Number(stage.dataset.h) || 0;
    let [left, top] = this.reach();
    const drawn = this.drawnReach();

    const most = { w: w + GROW_MAX, h: h + GROW_MAX };
    for (const id of drag.cards) {
      const card = this.card(id);
      if (!card) continue;
      const box = this.box(card);
      w = Math.max(w, box.x + drag.dx + box.w + ROOM);
      h = Math.max(h, box.y + drag.dy + box.h + ROOM);
      left = Math.max(left, Math.min(EDGE - box.x - drag.dx, drawn[0] + GROW_MAX));
      top = Math.max(top, Math.min(EDGE - box.y - drag.dy, drawn[1] + GROW_MAX));
    }
    this.reachTo([left, top]);
    w = Math.min(w, most.w);
    h = Math.min(h, most.h);

    stage.style.width = `${w}px`;
    stage.style.height = `${h}px`;
    const svg = stage.querySelector("svg");
    if (svg) {
      svg.setAttribute("width", w);
      svg.setAttribute("height", h);
    }
  },

  // The drag drawn where it is: every carried card moved, every joined line stretched from the
  // newest line the server answered.
  paint() {
    const drag = this.drag;
    this.grow(drag);
    this.drawLandings(drag);
    for (const id of drag.cards) {
      const card = this.card(id);
      if (!card) continue;
      card.style.transform = `translate(${drag.dx}px, ${drag.dy}px)`;
      card.dataset.dragging = "true";
    }

    this.hideTrunks(drag, true);
    for (const line of drag.lines) {
      const path = this.el.querySelector(`path[data-edge="${CSS.escape(line.id)}"]`);
      if (!path || line.base.points.length < 2) continue;
      const rest = [drag.dx - line.base.at[0], drag.dy - line.base.at[1]];
      const points = stretch({ ...line, points: line.base.points, dx: rest[0], dy: rest[1] });
      path.setAttribute("d", pathOf(points));
      this.hit(line.id)?.setAttribute("d", path.getAttribute("d"));
      this.placeDots(line.id, points);

      const label = this.label(line.id);
      const [lx, ly] =
        rest[0] === 0 && rest[1] === 0 && line.base.label ? line.base.label : labelAt(points);
      if (label) {
        label.style.left = `${lx}px`;
        label.style.top = `${ly}px`;
      }
    }
  },

  // Whether a card of the drag, let go now, lands elsewhere than under the pointer: the server's
  // last answer (`lands`), unless the release does something else with it.
  landsElsewhere(drag) {
    const back = drag.parent && drag.hover === drag.parent;
    return !drag.nest && !back && Object.keys(drag.lands).length > 0;
  },

  // An outline of each card the release puts elsewhere than it is held, where it lands.
  drawLandings(drag) {
    const stage = this.stage();
    stage?.querySelectorAll("[data-graph-landing]").forEach((outline) => outline.remove());
    if (!stage || !drag || !this.landsElsewhere(drag)) return;

    for (const [id, [x, y]] of Object.entries(drag.lands)) {
      const card = this.card(id);
      if (!card) continue;
      const { w, h } = this.box(card);
      const outline = document.createElement("div");
      outline.dataset.graphLanding = id;
      outline.setAttribute("aria-hidden", "true");
      Object.assign(outline.style, {
        position: "absolute",
        left: `${x}px`,
        top: `${y}px`,
        width: `${w}px`,
        height: `${h}px`,
        border: "2px dashed var(--pb-focus, #4f4bcc)",
        borderRadius: "14px",
        background: "color-mix(in srgb, var(--pb-focus, #4f4bcc) 10%, transparent)",
        pointerEvents: "none",
        zIndex: "9",
      });
      stage.appendChild(outline);
    }
  },

  // Asks the server for the lines where the card is now, and where it would land: one question at a
  // time, at most every ASK_EVERY ms, and only when the card moved since the last one.
  ask() {
    const drag = this.drag;
    if (!drag || drag.pending || drag.asking) return;
    if (drag.lines.length === 0 && drag.others.length === 0) return;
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

    Promise.resolve(this.pushEvent("graph_drag", { ids: drag.ids, dx: at[0], dy: at[1], seq }))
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
    drag.lands = reply.lands || {};
    if (!drag.nudging) this.sayDrag(drag);
    this.paint();
  },

  up(event) {
    const drag = this.drag;
    if (!drag || drag.pending) return;
    this.unlisten();
    drag.client = [event.clientX, event.clientY];
    this.dragTo(drag);

    if (!drag.moved) {
      this.drag = null;
      return;
    }

    this.release(drag);
  },

  // The drag let go: where it lands is asked of the server once.
  release(drag) {
    if (this.drag !== drag || drag.pending) return;
    const at = landed({ x: drag.x, y: drag.y, dx: drag.dx, dy: drag.dy, zoom: 1 });

    if (drag.parent && !drag.nest && drag.hover === drag.parent) return this.cancel(drag);

    drag.pending = true;
    drag.at = at;
    drag.sent = drag.ids.length > 1 ? this.places(drag) : [{ id: drag.id, ...at }];
    this.dropPill();
    if (drag.timer) clearTimeout(drag.timer);
    clearTimeout(drag.nestTimer);
    this.swallow();

    Promise.resolve(this.pushEvent(...this.landing(drag, at)))
      .then((reply) => (reply?.ok === false ? this.putBack(drag) : this.finish(drag)))
      .catch(() => {
        this.putBack(drag);
        this.note(this.el.dataset.noteOffline);
      });
  },

  // A library entry that is only pressed (`draggable="false"`), carried a little: the canvas's
  // note says so, in the entry's own words (`data-drag-tip`) or the canvas's
  // (`data-note-press-only`), and the release does not press it.
  pressOnlyDown(event, entry) {
    if (event.button !== 0) return;
    const [startX, startY] = [event.clientX, event.clientY];

    const move = (moved) => {
      if (Math.hypot(moved.clientX - startX, moved.clientY - startY) < TRAVEL) return;
      stop();
      this.note(entry.dataset.dragTip || this.el.dataset.notePressOnly);
      const swallow = (click) => {
        click.preventDefault();
        click.stopPropagation();
      };
      entry.addEventListener("click", swallow, { capture: true, once: true });
      window.addEventListener(
        "pointerup",
        () => setTimeout(() => entry.removeEventListener("click", swallow, true), 0),
        { once: true },
      );
    };
    const stop = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", stop);
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", stop);
  },

  // Whether the page only watches, which it says: for a press or a key that would change the draft.
  watching() {
    if (this.el.dataset.editable === "true") return false;
    this.note(this.el.dataset.noteWatching, { way: true });
    return true;
  },

  // A short line over the canvas saying why a move did nothing, gone after NOTE_FOR ms. With `way`
  // the button out of it shows beside it, when the page drew one (`data-graph-note-way`).
  note(text, { way = false } = {}) {
    const note = this.el.querySelector("[data-graph-note]");
    if (!note || !text) return;
    note.textContent = text;
    note.dataset.shown = "true";
    if (way) note.dataset.way = "true";
    else delete note.dataset.way;
    this.noteGoes(note);
  },

  // The line goes after NOTE_FOR ms, but not from under a pointer or the focus on its button.
  noteGoes(note) {
    clearTimeout(this.noteTimer);
    this.noteTimer = setTimeout(() => {
      if (this.el.querySelector("[data-graph-note-way]")?.matches(":hover, :focus"))
        return this.noteGoes(note);
      delete note.dataset.shown;
      delete note.dataset.way;
    }, NOTE_FOR);
  },

  // What the release asks the server: into the container held over, out of its parent onto the
  // stage, or to the place it was let go.
  landing(drag, at) {
    if (drag.ids.length > 1) return ["graph_place_many", { places: drag.sent }];
    if (drag.nest) {
      const params = { id: drag.id, container: drag.nest };
      if (Number.isInteger(drag.nestIndex)) params.index = drag.nestIndex;
      return ["graph_nest", params];
    }
    if (drag.parent) return ["graph_nest", { id: drag.id, container: "", x: at.x, y: at.y }];
    return ["graph_place", { id: drag.id, x: at.x, y: at.y }];
  },

  // THE ARROW KEYS. A drag with no pointer: each press moves the chosen containers by a step, and
  // the drag is let go once the keys rest. An arrow that Layers took (a row folded, opened or
  // chosen, `./pb_graph/tree.js`) moves nothing here.
  nudge(event) {
    const step = NUDGE[event.key];
    if (!step || event.defaultPrevented) return;
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const target = event.target;
    if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName)))
      return;
    if (this.drag && (!this.drag.nudging || this.drag.pending)) return;

    const selected = this.pressed?.id ?? this.el.querySelector("[data-card][data-selected]")?.dataset.id;
    const ids = (this.chosen.size > 0 ? [...this.chosen] : [selected]).filter(
      (id) => id && this.card(id) && !this.card(id).dataset.parent,
    );
    if (ids.length === 0 || this.watching()) return;
    event.preventDefault();

    let drag = this.drag;
    if (!drag) {
      drag = this.drag = this.dragState(this.card(ids[0]), ids, 0, 0);
      drag.moved = true;
      drag.nudging = true;
    }

    const size = event.shiftKey ? 32 : 8;
    drag.dx += step[0] * size;
    drag.dy += step[1] * size;
    this.paint();
    this.ask();

    clearTimeout(drag.rest);
    drag.rest = setTimeout(() => this.release(drag), NUDGE_REST);
  },

  places(drag) {
    return drag.ids.map((id) => {
      const card = this.card(id);
      const box = card ? this.box(card) : { x: 8, y: 8 };
      return { id, ...landed({ x: box.x, y: box.y, dx: drag.dx, dy: drag.dy, zoom: 1 }) };
    });
  },

  // SEVERAL PARTS CHOSEN. Shift-click (or ⌘-click, Ctrl-click) on a title or a step adds it or
  // takes it away; a plain press on a title, a step or the stage chooses one again, as the server
  // does.
  choose(event) {
    const grip = event.target.closest && event.target.closest("[data-grip]");
    const card = grip && grip.closest("[data-card]");
    const node = event.target.closest && event.target.closest("[data-graph-node]");
    const part = node
      ? { type: "node", id: node.dataset.graphNode }
      : card && { type: "container", id: card.dataset.id };

    if (adding(event) && part && this.el.dataset.editable === "true") {
      event.stopPropagation();
      event.preventDefault();
      this.toggleChosen(part.id);
    } else if (part || this.background(event)) {
      this.chosen.clear();
      this.paintChosen();
      this.pressed = part ? { ...part, at: Date.now() } : null;
    }
  },

  // Adds the part `id` (a container or a node) to the parts chosen together, or takes it away.
  // The first one added brings the part the server has selected along, so Shift-click on a second
  // part chooses both.
  toggleChosen(id) {
    if (this.chosen.size === 0) {
      const selected = this.selectedPart();
      if (selected && selected.id !== id) this.chosen.add(selected.id);
    }
    if (this.chosen.has(id)) this.chosen.delete(id);
    else this.chosen.add(id);
    this.paintChosen();
  },

  // The part pressed last is the selected one for the keys (the arrows, ⌘G, ⇧⌘G) until the
  // server marks it so (or PRESSED_FOR ms pass without that): a key pressed in between acts on
  // it, not on the one before.
  caughtUp() {
    if (!this.pressed) return;
    const selector =
      this.pressed.type === "node"
        ? "[data-graph-node][data-selected]"
        : "[data-card][data-selected]";
    const marked = this.el.querySelector(selector);
    const selected = marked && (marked.dataset.graphNode || marked.dataset.id);
    if (selected === this.pressed.id || Date.now() - this.pressed.at > PRESSED_FOR)
      this.pressed = null;
  },

  node(id) {
    return this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`);
  },

  // The containers among the parts chosen together.
  chosenCards() {
    return [...this.chosen].filter((id) => this.card(id));
  },

  // Marks the parts chosen together: their cards, their steps and their rows in Layers.
  paintChosen() {
    for (const id of this.chosen) if (!this.card(id) && !this.node(id)) this.chosen.delete(id);
    const mark = (el, id) => {
      if (this.chosen.has(id)) el.dataset.chosen = "true";
      else delete el.dataset.chosen;
    };
    this.el.querySelectorAll("[data-card]").forEach((card) => mark(card, card.dataset.id));
    this.el
      .querySelectorAll("[data-graph-node]")
      .forEach((node) => mark(node, node.dataset.graphNode));
    document
      .querySelectorAll("[data-graph-tree] [data-tree-row]")
      .forEach((row) => mark(row, row.dataset.treeRow));
  },

  // A Shift-drag on the bare stage draws a box; the containers on the stage it touches are chosen.
  marqueeDown(event) {
    if (event.button !== 0) return;
    event.preventDefault();
    this.endMarquee();
    const box = document.createElement("div");
    box.dataset.graphMarquee = "";
    Object.assign(box.style, {
      position: "absolute",
      border: "1px solid var(--pb-focus, #4f4bcc)",
      background: "color-mix(in srgb, var(--pb-focus, #4f4bcc) 8%, transparent)",
      pointerEvents: "none",
      zIndex: "30",
    });
    this.stage().appendChild(box);
    this.marquee = { from: this.stagePoint(event.clientX, event.clientY), box, rect: null };
    window.addEventListener("pointermove", this.onMarqueeMove);
    window.addEventListener("pointerup", this.onMarqueeUp);
    window.addEventListener("pointercancel", this.onMarqueeUp);
  },

  marqueeMove(event) {
    const marquee = this.marquee;
    if (!marquee) return;
    const to = this.stagePoint(event.clientX, event.clientY);
    const rect = {
      x: Math.min(marquee.from.x, to.x),
      y: Math.min(marquee.from.y, to.y),
      w: Math.abs(to.x - marquee.from.x),
      h: Math.abs(to.y - marquee.from.y),
    };
    marquee.rect = rect;
    Object.assign(marquee.box.style, {
      left: `${rect.x}px`,
      top: `${rect.y}px`,
      width: `${rect.w}px`,
      height: `${rect.h}px`,
    });
  },

  marqueeUp(event) {
    const marquee = this.marquee;
    if (!marquee) return;
    this.marqueeMove(event);
    this.endMarquee();
    if (!marquee.rect || marquee.rect.w + marquee.rect.h < TRAVEL) return;

    this.swallow();
    this.chosen = new Set(this.boxed(marquee.rect));
    this.paintChosen();
  },

  // What a box drawn on the stage chooses: the containers on the stage it touches, or, when it
  // touches steps that all sit in one container and no other container on the stage, those steps.
  boxed(rect) {
    const cards = Array.from(this.el.querySelectorAll("[data-card]:not([data-parent])")).filter(
      (card) => touches(this.box(card), rect),
    );
    const nodes = Array.from(this.el.querySelectorAll("[data-graph-node]")).filter((node) =>
      touches(this.nodeBox(node), rect),
    );
    const homes = new Set(nodes.map((node) => node.closest("[data-card]")?.dataset.id));
    const top = (id) => {
      let card = this.card(id);
      while (card?.dataset.parent) card = this.card(card.dataset.parent);
      return card?.dataset.id;
    };

    if (nodes.length > 0 && homes.size === 1 && cards.length <= 1) {
      const [home] = homes;
      if (cards.length === 0 || cards[0].dataset.id === top(home))
        return nodes.map((node) => node.dataset.graphNode);
    }
    return cards.map((card) => card.dataset.id);
  },

  // A step's box on the stage, from where the page draws it.
  nodeBox(node) {
    const rect = node.getBoundingClientRect();
    const zoom = this.zoom();
    const at = this.stagePoint(rect.left, rect.top);
    return { x: at.x, y: at.y, w: rect.width / zoom, h: rect.height / zoom };
  },

  endMarquee() {
    this.marquee?.box.remove();
    this.marquee = null;
    window.removeEventListener("pointermove", this.onMarqueeMove);
    window.removeEventListener("pointerup", this.onMarqueeUp);
    window.removeEventListener("pointercancel", this.onMarqueeUp);
  },

  // Delete with several chosen removes them all, once asked, as one undo step.
  deleteChosen(event) {
    if (this.chosen.size < 2 || this.el.dataset.editable !== "true") return;
    if (event.key !== "Delete" && event.key !== "Backspace") return;
    const target = event.target;
    if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName)))
      return;

    event.preventDefault();
    event.stopImmediatePropagation();
    const ids = [...this.chosen];
    const words =
      ids.some((id) => !this.card(id)) && this.el.dataset.askRemoveParts
        ? this.el.dataset.askRemoveParts
        : this.el.dataset.askRemoveMany || "";
    this.askFirst(words.replace("{count}", ids.length), () => {
      this.chosen.clear();
      this.paintChosen();
      this.pushEvent("graph_remove_many", { ids });
    });
  },

  // The canvas's own small window asking before a change that removes several parts: its
  // question, a Remove press that runs `yes`, and Keep. Escape, Keep or a press outside it does
  // nothing. Focus starts on Keep and goes back where it was.
  askFirst(question, yes) {
    const pop = this.el.querySelector("[data-graph-ask]");
    if (!pop) return;
    this.closeAskFirst();
    const back = document.activeElement;
    const text = document.createElement("p");
    text.id = "pb-graph-ask-text";
    text.className = "m-0 text-[13px] font-semibold text-(--pb-text-code)";
    text.textContent = question;
    const row = document.createElement("div");
    row.className = "mt-3 flex justify-end gap-2";
    const button = (key, words, look) => {
      const el = document.createElement("button");
      el.type = "button";
      el.dataset.graphAsk = key;
      el.textContent = words;
      el.className = `h-8 rounded-[9px] px-3 text-[12px] font-semibold ${look}`;
      return el;
    };
    const keep = button(
      "keep",
      pop.dataset.keep,
      "border border-(--pb-border) bg-(--pb-float) text-(--pb-text-2) hover:bg-(--pb-work)",
    );
    const remove = button("remove", pop.dataset.remove, "bg-(--pb-danger-5) text-(--pb-on-signal) hover:brightness-90");
    row.append(keep, remove);
    pop.replaceChildren(text, row);
    pop.setAttribute("aria-labelledby", text.id);
    pop.hidden = false;
    pop.dataset.pbModal = "";

    const done = (go) => {
      this.closeAskFirst();
      back?.focus?.({ preventScroll: true });
      if (go) yes();
    };
    keep.addEventListener("click", () => done(false));
    remove.addEventListener("click", () => done(true));
    this.waiting = {
      pop,
      away: (event) => !pop.contains(event.target) && done(false),
      key: (event) => {
        if (event.key !== "Escape") return;
        event.preventDefault();
        event.stopPropagation();
        done(false);
      },
    };
    window.addEventListener("pointerdown", this.waiting.away, true);
    window.addEventListener("keydown", this.waiting.key, true);
    keep.focus({ preventScroll: true });
  },

  closeAskFirst() {
    const waiting = this.waiting;
    if (!waiting) return;
    this.waiting = null;
    waiting.pop.hidden = true;
    delete waiting.pop.dataset.pbModal;
    waiting.pop.replaceChildren();
    window.removeEventListener("pointerdown", waiting.away, true);
    window.removeEventListener("keydown", waiting.key, true);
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

  // The server took the move, and its patch has drawn the card and its lines there. One let go
  // before the page could show that it lands elsewhere is told of now.
  finish(drag = this.drag) {
    if (!drag || this.drag !== drag) return;
    this.drag = null;
    this.clearCards(drag);
    if (this.movedOn(drag)) this.note(this.el.dataset.noteSettled);
  },

  // Whether a card stands neither where it was let go nor where its outline was.
  movedOn(drag) {
    if (drag.nest) return false;
    return drag.sent.some(({ id, x, y }) => {
      const card = this.card(id);
      if (!card || card.dataset.parent) return false;
      const box = this.box(card);
      const shown = [[x, y], drag.lands[id] || [x, y]];
      return !shown.some(([left, top]) => box.x === left && box.y === top);
    });
  },

  // The server did not take the move, or never answered: the card and its lines go back.
  putBack(drag = this.drag) {
    if (!drag || this.drag !== drag) return;
    this.drag = null;
    this.clearCards(drag);
    this.shrink();

    for (const line of drag.lines) {
      const path = this.el.querySelector(`path[data-edge="${CSS.escape(line.id)}"]`);
      path?.setAttribute("d", line.d);
      if (path) this.placeDots(line.id, readPoints(path.dataset.points));
      this.hit(line.id)?.setAttribute("d", line.d);
      const label = this.label(line.id);
      if (label && line.label) [label.style.left, label.style.top] = line.label;
    }
  },

  cancel(drag = this.drag) {
    if (!drag || drag.pending) return;
    this.unlisten();
    if (drag.timer) clearTimeout(drag.timer);
    this.putBack(drag);
  },

  // A shared trunk of a line being stretched is hidden while the drag goes on: it stands where the
  // server drew it, and the patch after the drop draws it again where the lines meet now.
  hideTrunks(drag, hidden) {
    const ids = new Set(drag.lines.map((line) => line.id));
    this.el.querySelectorAll("[data-trunk-of]").forEach((trunk) => {
      if (!trunk.dataset.trunkOf.split(" ").some((id) => ids.has(id))) return;
      if (hidden) trunk.setAttribute("visibility", "hidden");
      else trunk.removeAttribute("visibility");
    });
  },

  clearCards(drag) {
    this.drawGuides([]);
    this.drawLandings(null);
    this.dropPill();
    this.hideTrunks(drag, false);
    clearTimeout(drag.nestTimer);
    if (drag.nest) delete this.card(drag.nest)?.dataset.nestTarget;
    this.el.querySelectorAll("[data-graph-insert]").forEach((line) => line.remove());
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

  // The browser's own drag and drop never starts from a card, a node or a library entry: the
  // pointer carries them, so a drag the browser began would cancel it.
  dragStart(event) {
    const target = event.target.closest && event.target;
    if (
      (this.drag && !this.drag.pending) ||
      this.piece ||
      (target && target.closest("[data-graph-entry], [data-graph-node], [data-card]"))
    )
      event.preventDefault();
  },

  // AN ARROW'S END, CARRIED TO ANOTHER CARD: a chosen arrow shows a handle on each end; the line is
  // drawn from its other end to the pointer, snaps to a card within CONNECT_SNAP px, and a release
  // on another card pushes `graph_reconnect` once. Let go anywhere else, or Escape, and it goes back.
  reconnectDown(event, handle) {
    if (event.button !== 0) return;
    const path = this.el.querySelector(`path[data-edge="${CSS.escape(handle.dataset.edgeOf)}"]`);
    if (!path) return;
    event.preventDefault();
    event.stopPropagation();
    this.cancel();
    this.endConnect();

    const points = readPoints(path.dataset.points);
    const end = handle.dataset.edgeEnd;
    const fixed = end === "to" ? points[0] : points[points.length - 1];
    const side = end === "to" ? path.dataset.fromSide : path.dataset.toSide;
    const connect = {
      edge: handle.dataset.edgeOf,
      end,
      from: end === "to" ? path.dataset.from : path.dataset.to,
      now: end === "to" ? path.dataset.to : path.dataset.from,
      side,
      start: fixed,
      client: [event.clientX, event.clientY],
      targets: new Set(Object.keys(this.endBoxes())),
      over: null,
      moved: false,
      path,
      line: this.connectLine(),
    };
    path.style.opacity = "0.25";
    this.connecting = connect;

    window.addEventListener("pointermove", this.onConnectMove);
    window.addEventListener("pointerup", this.onConnectUp);
    window.addEventListener("pointercancel", this.onConnectCancel);
    window.addEventListener("keydown", this.onConnectKey);
  },

  // A LINE DRAGGED FROM A PORT TO A CARD: the cards the kind would take are lit as soon as the
  // server says which, the line snaps to a lit card within CONNECT_SNAP px, and a release on a card
  // pushes `graph_connect` once; a release on the bare stage makes nothing.
  connectDown(event, port) {
    const card = this.end(port.dataset.portOf);
    if (event.button !== 0 || !card) return;
    event.preventDefault();
    event.stopPropagation();
    this.cancel();
    this.endConnect();

    const from = port.dataset.portOf;
    const connect = {
      from,
      side: port.dataset.port,
      start: portPoint(this.endBox(card), port.dataset.port, Number(port.dataset.portY) || null),
      client: [event.clientX, event.clientY],
      targets: null,
      over: null,
      moved: false,
      line: this.connectLine(),
    };
    this.connecting = connect;
    card.dataset.connect = "from";

    Promise.resolve(this.pushEvent("graph_connect_start", { from }))
      .then((reply) => this.lit(connect, reply?.targets || [], reply?.refused))
      .catch(() => this.lit(connect, []));

    window.addEventListener("pointermove", this.onConnectMove);
    window.addEventListener("pointerup", this.onConnectUp);
    window.addEventListener("pointercancel", this.onConnectCancel);
    window.addEventListener("keydown", this.onConnectKey);
  },

  connectLine() {
    const svg = this.el.querySelector("svg[data-graph-edges]") || this.el.querySelector("svg");
    if (!svg) return null;
    const line = document.createElementNS("http://www.w3.org/2000/svg", "path");
    line.setAttribute("data-connect-line", "");
    line.setAttribute("fill", "none");
    line.setAttribute("stroke", "var(--pb-focus, #4f4bcc)");
    line.setAttribute("stroke-width", "2");
    line.setAttribute("stroke-dasharray", "6 4");
    svg.appendChild(line);
    return line;
  },

  lit(connect, targets, refused) {
    if (this.connecting !== connect) return;
    connect.targets = new Set(targets);
    connect.refused = refused || {};
    this.el.querySelectorAll("[data-end]").forEach((card) => {
      if (card.dataset.end === connect.from && !connect.targets.has(connect.from)) return;
      card.dataset.connect = connect.targets.has(card.dataset.end) ? "target" : "dull";
    });
    this.connectTo(connect);
  },

  connectMove(event) {
    const connect = this.connecting;
    if (!connect) return;
    connect.client = [event.clientX, event.clientY];
    connect.moved = true;
    this.connectTo(connect);
    this.edgeScroll(connect, () => this.connectTo(connect));
  },

  // The line from the port to the pointer, or to the side of the lit card it snapped to. A carried
  // end lights the port of that card nearest the pointer and runs to it.
  connectTo(connect) {
    const at = this.stagePoint(...connect.client);
    const boxes = this.endBoxes();
    const over = connect.targets
      ? nearestCard({ at, boxes, ids: connect.targets, near: CONNECT_SNAP })
      : null;
    this.markOver(connect, over);

    const port =
      connect.edge && over
        ? nearestPort({
            box: boxes[over],
            at,
            sides: (this.el.dataset.sides || "left right top bottom").split(" "),
            portY: Number(this.el.dataset.portY) || null,
          })
        : null;
    if (connect.edge) this.litPort(connect, over, at, PORT_REACH / this.zoom(), port);
    else this.ringPort(connect, over && { of: over, side: sideFacing(boxes[over], connect.start).side });
    this.sayConnect(connect, at, over, boxes);

    const end = connect.port
      ? connect.port.point
      : over
        ? sideFacing(boxes[over], connect.start).point
        : [Math.round(at.x), Math.round(at.y)];
    connect.line?.setAttribute("d", pathOf(connectPath(connect.start, connect.side, end)));
  },

  // The port a new line lands on, ringed as a carried end's is.
  ringPort(connect, ring) {
    const was = connect.ring;
    if (was?.of === ring?.of && was?.side === ring?.side) return;
    if (was) delete this.portEl(was.of, was.side)?.dataset.lit;
    connect.ring = ring || null;
    const el = ring && this.portEl(ring.of, ring.side);
    if (el) el.dataset.lit = "true";
  },

  // What the release does with the line, in the drop pill: joins the card it snapped to, or is
  // refused on a card the server said no to, with its reason. The keyboard's line has its note.
  sayConnect(connect, at, over, boxes) {
    if (connect.keyboard || !connect.moved) return this.dropPill();
    if (over && !(connect.edge && over === connect.now))
      return this.pill(connect.client, this.said("connect", { name: this.partName(over) }));
    const under = !over && connect.targets ? cardAt({ at, boxes }) : null;
    if (!under) return this.dropPill();
    const reason = connect.refused?.[under] || this.said("refusedWhy");
    this.pill(connect.client, this.said("refused", { reason }), "no");
  },

  markOver(connect, over) {
    if (connect.over === over) return;
    if (connect.over) delete this.end(connect.over)?.dataset.connectOver;
    connect.over = over;
    if (over) this.end(over).dataset.connectOver = "true";
  },

  // WHAT A LINE JOINS: the cards, or the nodes when the kind's edges join nodes (`data-end`). A
  // node's box is the stage box the server drew it at (`data-x`, `data-y`, `data-end-w`,
  // `data-end-h`); a card's is its own.
  end(id) {
    return this.el.querySelector(`[data-end="${CSS.escape(id)}"]`);
  },

  endBox(el) {
    if (!el.dataset.endW) return this.box(el);
    return {
      x: Number(el.dataset.x),
      y: Number(el.dataset.y),
      w: Number(el.dataset.endW),
      h: Number(el.dataset.endH),
    };
  },

  endBoxes() {
    const boxes = {};
    this.el.querySelectorAll("[data-end]").forEach((el) => {
      boxes[el.dataset.end] = this.endBox(el);
    });
    return boxes;
  },

  cardBoxes() {
    const boxes = {};
    this.el.querySelectorAll("[data-card]").forEach((card) => {
      boxes[card.dataset.id] = this.box(card);
    });
    return boxes;
  },

  connectUp(event) {
    const connect = this.connecting;
    if (!connect) return;
    connect.client = [event.clientX, event.clientY];
    this.connectTo(connect);

    const at = this.stagePoint(event.clientX, event.clientY);
    const to = connect.over || cardAt({ at, boxes: this.endBoxes() });
    this.endConnect();
    if (!connect.moved || !to) return;

    this.swallow();
    const side = connect.port && connect.port.of === to ? connect.port.side : null;
    if (!connect.edge) this.pushEvent("graph_connect", { from: connect.from, to });
    else if (to !== connect.now)
      this.pushEvent("graph_reconnect", {
        id: connect.edge,
        end: connect.end,
        to,
        ...(side ? { side } : {}),
      });
    else if (side) this.pushEvent("graph_route", { id: connect.edge, end: connect.end, side });
  },

  endConnect() {
    const connect = this.connecting;
    if (!connect) return;
    this.connecting = null;
    connect.line?.remove();
    if (connect.path) connect.path.style.opacity = "";
    if (connect.port) delete this.portEl(connect.port.of, connect.port.side)?.dataset.lit;
    if (connect.ring) delete this.portEl(connect.ring.of, connect.ring.side)?.dataset.lit;
    this.dropPill();
    this.el.querySelectorAll("[data-connect], [data-connect-over]").forEach((card) => {
      delete card.dataset.connect;
      delete card.dataset.connectOver;
    });
    window.removeEventListener("pointermove", this.onConnectMove);
    window.removeEventListener("pointerup", this.onConnectUp);
    window.removeEventListener("pointercancel", this.onConnectCancel);
    window.removeEventListener("keydown", this.onConnectKey);
  },

  // The screen px the stage's zero point sits in from the scroll area's left and top: the padding
  // round the stage and the stage's own reach, at the zoom it has.
  air() {
    const zoom = this.zoom();
    const reach = this.reach();
    return this.padding().map((px, axis) => px + reach[axis] * zoom);
  },

  // The same to where the cards' own room starts, which the minimap draws from.
  mapAir() {
    const zoom = this.zoom();
    const drawn = this.drawnReach();
    return this.air().map((px, axis) => px - drawn[axis] * zoom);
  },

  // The whole stage as the server drew it, the room left of and above zero counted in.
  whole() {
    const { w, h } = this.stage().dataset;
    const [left, top] = this.drawnReach();
    return { w: Number(w) + left, h: Number(h) + top };
  },

  // The air round the stage, as CSS padded it (the viewport's own width and height).
  padding() {
    const air = this.el.querySelector("[data-graph-air]");
    if (!air) return [0, 0];
    const style = getComputedStyle(air);
    return [Number.parseFloat(style.paddingLeft) || 0, Number.parseFloat(style.paddingTop) || 0];
  },

  // The view opens on every card: at the zoom it had when they all fit the view there, zoomed out
  // until they do otherwise (the Canvas shown again after Code or Outline opens the same way). A
  // view laid out after the hook mounted (a narrow pane, a panel that slides in) opens again on
  // each resize until the person presses, types or scrolls anywhere on the page, or the view is
  // zoomed or fitted (`opening`, `acted/0`).
  open() {
    const viewport = this.viewport();
    const box = boxOf(Object.values(this.topBoxes()));
    if (!viewport || !box || !this.el.querySelector("[data-graph-air]")) return;
    const zoom = this.zoom();
    const fits = box.w * zoom <= viewport.clientWidth && box.h * zoom <= viewport.clientHeight;
    if (fits) this.home();
    else this.fit(null, { most: Math.round(zoom * 100) });
  },

  // The cards' middle at the view's middle when they fit it, their top left corner near the view's
  // otherwise. Never on empty air.
  home() {
    const viewport = this.viewport();
    const box = boxOf(Object.values(this.topBoxes()));
    if (!viewport || !box || !this.el.querySelector("[data-graph-air]")) return;
    const zoom = this.zoom();
    const air = this.air();
    const [vw, vh] = [viewport.clientWidth, viewport.clientHeight];
    const left = air[0] + box.x * zoom - Math.max(FIT_PAD, (vw - box.w * zoom) / 2);
    const top = air[1] + box.y * zoom - Math.max(FIT_PAD, (vh - box.h * zoom) / 2);
    viewport.scrollLeft = Math.max(0, left);
    viewport.scrollTop = Math.max(0, top);
    this.airWas = this.padding();
    this.widthWas = vw;
  },

  // The air follows the view's size so what was in view stays: the same middle when the view gets
  // wider or narrower (a side panel folds), the same top when a bar or the code drawer changes its
  // height. A ResizeObserver calls this too, since those change the view with the window still.
  resized() {
    this.fill();
    const viewport = this.viewport();
    const was = this.airWas;
    const air = this.padding();
    const width = viewport ? viewport.clientWidth : 0;
    const widthWas = this.widthWas ?? width;
    this.airWas = air;
    this.widthWas = width;
    if (this.opening && viewport) {
      this.open();
      this.paintFrame();
      return;
    }
    if (!viewport || !was) return;
    viewport.scrollLeft += air[0] - was[0] - (width - widthWas) / 2;
    viewport.scrollTop += air[1] - was[1];
    this.paintFrame();
  },

  topBoxes() {
    const boxes = {};
    this.el.querySelectorAll("[data-card]:not([data-parent])").forEach((card) => {
      boxes[card.dataset.id] = this.box(card);
    });
    return boxes;
  },

  // Space held pans (the open hand); in a text field it stays the field's.
  space(event) {
    if (event.code !== "Space" && event.key !== " ") return;
    const target = event.target;
    if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName)))
      return;
    const viewport = this.viewport();
    if (event.type === "keydown") {
      if (!this.el.contains(document.activeElement) && document.activeElement !== document.body)
        return;
      event.preventDefault();
      this.spaceHeld = true;
      if (viewport) viewport.dataset.spaceHeld = "true";
    } else {
      this.spaceHeld = false;
      if (viewport) delete viewport.dataset.spaceHeld;
    }
  },

  panAnywhere(event) {
    const viewport = this.viewport();
    if (!viewport || !event.target.closest || !viewport.contains(event.target)) return false;
    return event.button === 1 || (this.spaceHeld && event.button === 0);
  },

  fitKey(event) {
    if (!event.shiftKey || event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.code !== "Digit2" && event.key !== "@") return;
    const target = event.target;
    if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName)))
      return;
    const selected =
      this.el.querySelector("[data-card][data-selected]")?.dataset.id ||
      this.el.querySelector("[data-graph-node][data-selected]")?.closest("[data-card]")?.dataset.id;
    const home = (id) => (this.card(id) ? id : this.node(id)?.closest("[data-card]")?.dataset.id);
    const ids =
      this.chosen.size > 0
        ? [...new Set([...this.chosen].map(home).filter(Boolean))]
        : [selected].filter(Boolean);
    if (ids.length === 0) return;
    event.preventDefault();
    this.fit(ids, { say: true });
  },

  // THE BARE STAGE PANS, AND ZOOMS ABOUT THE POINTER.
  background(event) {
    const viewport = this.viewport();
    const target = event.target;
    return !!(
      viewport &&
      target.closest &&
      viewport.contains(target) &&
      !target.closest(FOREGROUND)
    );
  },

  panDown(event) {
    if (event.button !== 0 && event.button !== 1) return;
    const viewport = this.viewport();
    if (event.button === 1 || this.spaceHeld) {
      event.preventDefault();
      event.stopPropagation();
    }

    const pan = (this.pan ||= { pointers: new Map(), moved: false, pinch: null });
    pan.pointers.set(event.pointerId, [event.clientX, event.clientY]);

    if (pan.pointers.size === 1) {
      this.panFrom(pan, [event.clientX, event.clientY]);
      window.addEventListener("pointermove", this.onPanMove);
      window.addEventListener("pointerup", this.onPanUp);
      window.addEventListener("pointercancel", this.onPanUp);
    } else if (pan.pointers.size === 2) {
      const [a, b] = Array.from(pan.pointers.values());
      pan.pinch = { distance: Math.hypot(a[0] - b[0], a[1] - b[1]) || 1, zoom: this.zoom() * 100 };
      pan.moved = true;
    }
    viewport.dataset.panning = "true";
  },

  // Tells a page that asked (`data-pan-event`) that the person moved the view by hand.
  sayPanned() {
    const event = this.el.dataset.panEvent;
    if (event) this.pushEvent(event, {});
  },

  panFrom(pan, [x, y]) {
    const viewport = this.viewport();
    pan.from = [x, y];
    pan.scroll = [viewport.scrollLeft, viewport.scrollTop];
  },

  panMove(event) {
    const pan = this.pan;
    if (!pan || !pan.pointers.has(event.pointerId)) return;
    pan.pointers.set(event.pointerId, [event.clientX, event.clientY]);

    if (pan.pinch && pan.pointers.size >= 2) {
      const [a, b] = Array.from(pan.pointers.values());
      const distance = Math.hypot(a[0] - b[0], a[1] - b[1]);
      this.zoomTo(
        (pan.pinch.zoom * distance) / pan.pinch.distance,
        (a[0] + b[0]) / 2,
        (a[1] + b[1]) / 2,
      );
      return;
    }

    const dx = event.clientX - pan.from[0];
    const dy = event.clientY - pan.from[1];
    if (!pan.moved && Math.hypot(dx, dy) < TRAVEL) return;
    if (!pan.moved) this.sayPanned();
    pan.moved = true;

    const viewport = this.viewport();
    viewport.scrollLeft = pan.scroll[0] - dx;
    viewport.scrollTop = pan.scroll[1] - dy;
  },

  panUp(event) {
    const pan = this.pan;
    if (!pan) return;
    pan.pointers.delete(event.pointerId);

    if (pan.pointers.size === 1) {
      pan.pinch = null;
      this.panFrom(pan, Array.from(pan.pointers.values())[0]);
      return;
    }
    if (pan.pointers.size > 0) return;

    if (pan.moved) this.swallow();
    this.pan = null;
    this.unlistenPan();
  },

  unlistenPan() {
    window.removeEventListener("pointermove", this.onPanMove);
    window.removeEventListener("pointerup", this.onPanUp);
    window.removeEventListener("pointercancel", this.onPanUp);
    const viewport = this.viewport();
    if (viewport) delete viewport.dataset.panning;
  },

  // Ctrl or ⌘ with the wheel, and a trackpad's pinch, zoom about the pointer; a plain wheel scrolls.
  wheel(event) {
    if (!(event.ctrlKey || event.metaKey)) return;
    const viewport = this.viewport();
    if (!viewport || !viewport.contains(event.target)) return;
    event.preventDefault();

    const now = Math.round(this.zoom() * 100);
    const base =
      this.zoomExact !== undefined && Math.round(this.zoomExact) === now ? this.zoomExact : now;
    const stage = this.stage();
    const exact = Math.min(
      Number(stage.dataset.max) || 400,
      Math.max(Number(stage.dataset.min) || 10, wheelZoom({ percent: base, deltaY: event.deltaY })),
    );

    this.zoomTo(exact, event.clientX, event.clientY);
    this.zoomExact = exact;
  },

  // The stage drawn at `percent`, the point under the pointer kept there, and the server told once
  // the zoom rests.
  zoomTo(percent, clientX, clientY) {
    this.acted();
    const viewport = this.viewport();
    const stage = this.stage();
    if (!viewport || !stage) return;

    const from = this.zoom();
    const next = zoomIn({
      percent,
      min: Number(stage.dataset.min) || 10,
      max: Number(stage.dataset.max) || 400,
    });
    this.zoomExact = undefined;
    if (next === Math.round(from * 100)) return;

    const rect = viewport.getBoundingClientRect();
    const offset = [clientX - rect.left, clientY - rect.top];
    const air = this.padding();
    const left = zoomAbout({
      scroll: viewport.scrollLeft,
      offset: offset[0],
      from,
      to: next / 100,
      air: air[0],
    });
    const top = zoomAbout({
      scroll: viewport.scrollTop,
      offset: offset[1],
      from,
      to: next / 100,
      air: air[1],
    });

    this.drawZoom(next);
    viewport.scrollLeft = left;
    viewport.scrollTop = top;

    this.zoomWanted = next;
    clearTimeout(this.zoomTimer);
    this.zoomTimer = setTimeout(() => this.sendZoom(next), ZOOM_REST);
    this.fill();
    if (this.drag?.moved && !this.drag.pending) this.dragTo(this.drag);
  },

  sendZoom(zoom) {
    Promise.resolve(this.pushEvent("graph_zoom", { zoom }))
      .catch(() => {})
      .finally(() => {
        if (this.zoomWanted === zoom) this.zoomWanted = null;
      });
  },

  drawZoom(percent) {
    const stage = this.stage();
    stage.dataset.zoom = String(percent);
    stage.style.setProperty("--pb-graph-zoom", String(percent / 100));
    const label = this.el.querySelector("#pb-graph-zoom-label");
    if (label) label.textContent = `${percent}%`;
    this.paintFrame();
  },

  // A patch drawn before the server heard of the zoom the hook set keeps the hook's.
  keepZoom() {
    const stage = this.stage();
    if (this.zoomWanted == null || !stage) return;
    if (Number(stage.dataset.zoom) !== this.zoomWanted) this.drawZoom(this.zoomWanted);
  },

  selectedCard() {
    return (
      this.el.querySelector("[data-card][data-selected]")?.dataset.id ||
      this.el.querySelector("[data-graph-node][data-selected]")?.closest("[data-card]")?.dataset.id
    );
  },

  // A card the server just added, or one chosen in Layers, brought into view with the least
  // scroll: the view moves only as far as it takes to show all of it, FIT_PAD px round it, and
  // not at all when it is in view already.
  reveal(id) {
    if (!id) return;
    const card = this.card(id);
    const viewport = this.viewport();
    if (!card || !viewport) return;
    const [left, top] = revealScroll({
      box: this.box(card),
      zoom: this.zoom(),
      air: this.air(),
      scroll: [viewport.scrollLeft, viewport.scrollTop],
      vw: viewport.clientWidth,
      vh: viewport.clientHeight,
      pad: FIT_PAD,
    });
    if (left === viewport.scrollLeft && top === viewport.scrollTop) return;
    viewport.scrollTo({ left, top, behavior: "smooth" });
  },

  // The containers `ids` (every card on the stage when none are named) fill the view: the zoom
  // that fits them is drawn at once and told to the server, and the view is centred on them, or
  // opens on their first cards when they are bigger than it. A fit the person asked for (`say`)
  // goes down to the canvas's smallest zoom, and says in its note when that still leaves some of
  // them out; any other never goes below `FIT_LEAST`.
  fit(ids, { most, say = false } = {}) {
    const viewport = this.viewport();
    const stage = this.stage();
    if (!viewport || !stage) return;

    const boxes = Array.isArray(ids) && ids.length > 0
      ? ids.map((id) => this.card(id)).filter(Boolean).map((card) => this.box(card))
      : Object.values(this.topBoxes());
    const box = boxOf(boxes);
    if (!box) return;

    const zoom = fitZoom({
      w: box.w,
      h: box.h,
      vw: viewport.clientWidth,
      vh: viewport.clientHeight,
      min: Number(stage.dataset.min),
      max: Math.min(Number(stage.dataset.max), most ?? Infinity),
      step: Number(stage.dataset.step) || 10,
      pad: FIT_PAD,
      least: say ? undefined : FIT_LEAST,
    });

    if (zoom !== null && zoom !== Math.round(this.zoom() * 100)) {
      this.drawZoom(zoom);
      this.zoomWanted = zoom;
      clearTimeout(this.zoomTimer);
      this.sendZoom(zoom);
      this.fill();
    }

    const [left, top] = centreOn({
      box,
      zoom: this.zoom(),
      air: this.air(),
      vw: viewport.clientWidth,
      vh: viewport.clientHeight,
      pad: FIT_PAD,
    });
    viewport.scrollLeft = left;
    viewport.scrollTop = top;
    this.paintFrame();

    const zoomed = this.zoom();
    const room = [viewport.clientWidth - 2 * FIT_PAD, viewport.clientHeight - 2 * FIT_PAD];
    if (say && (box.w * zoomed > room[0] || box.h * zoomed > room[1]))
      this.note(this.el.dataset.noteFitLeast);
  },

  // A press or a drag on the minimap scrolls the view there as it goes.
  miniDown(event) {
    const map = event.target.closest && event.target.closest("[data-minimap]");
    if (!map || event.button !== 0) return;
    event.preventDefault();
    this.mini = { map };
    this.sayPanned();
    this.miniTo(event);
    window.addEventListener("pointermove", this.onMiniMove);
    window.addEventListener("pointerup", this.onMiniUp);
    window.addEventListener("pointercancel", this.onMiniUp);
  },

  miniMove(event) {
    if (this.mini) this.miniTo(event);
  },

  miniUp() {
    this.mini = null;
    window.removeEventListener("pointermove", this.onMiniMove);
    window.removeEventListener("pointerup", this.onMiniUp);
    window.removeEventListener("pointercancel", this.onMiniUp);
  },

  miniTo(event) {
    const viewport = this.viewport();
    const stage = this.stage();
    if (!this.mini || !viewport || !stage) return;
    const rect = this.mini.map.getBoundingClientRect();
    if (!(rect.width > 0 && rect.height > 0)) return;

    const [left, top] = miniScroll({
      fx: (event.clientX - rect.left) / rect.width,
      fy: (event.clientY - rect.top) / rect.height,
      ...this.whole(),
      zoom: this.zoom(),
      air: this.mapAir(),
      vw: viewport.clientWidth,
      vh: viewport.clientHeight,
    });
    viewport.scrollLeft = left;
    viewport.scrollTop = top;
    this.paintFrame();
  },

  paintFrame() {
    const frame = this.el.querySelector("[data-minimap-frame]");
    const viewport = this.viewport();
    const stage = this.stage();
    if (!frame || !viewport || !stage) return;

    const { w, h } = this.whole();
    if (!(w > 0 && h > 0)) return;

    const shown = frameOf({
      scroll: [viewport.scrollLeft, viewport.scrollTop],
      view: [viewport.clientWidth, viewport.clientHeight],
      w,
      h,
      zoom: this.zoom(),
      air: this.mapAir(),
    });
    frame.style.left = `${shown.left}%`;
    frame.style.top = `${shown.top}%`;
    frame.style.width = `${shown.width}%`;
    frame.style.height = `${shown.height}%`;
  },
};

Object.assign(PbGraph, Pieces, Quick, Menu, Tree, Wire, Reroute, Keys, Pill);

export default PbGraph;
