// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S PIECES: a node, or a library entry, carried with the pointer (mouse, pen or
// finger) to an exact place. `PbGraph` (`../pb_graph.js`) mixes these in.
//
// A press on a node or an entry that travels lifts a copy of it under the pointer. Over a
// container, a line shows where it would go among that container's nodes; let go there and the
// hook pushes `graph_move` (a node: `id`, `container`, `index`) or `graph_drop` (an entry: `entry`,
// `container`, `index`) once. An entry let go on the bare stage pushes `graph_drop` with the stage
// point (`entry`, `x`, `y`): a new container there holding it. Held within 10 px of an arrow, off
// every card, the arrow is lit thicker and outlined; let go there and
// the hook pushes `graph_insert` (an entry: `edge`, `entry`) or `graph_splice` (a node: `edge`,
// `node`): the piece goes between the two cards it joins. Anywhere else, or on Escape, nothing
// happens. All the while the drop pill (`./pill.js`) beside the pointer says which of these the
// release does. A press that did not travel is a click: a node is chosen, an entry
// picked, as before. The browser's own drag and drop is kept off these, so it never steals the
// pointer.

import { cardAt, dropIndex, nearestEdge, readPoints } from "./geometry.js";

const TRAVEL = 4;
const GHOST_OFFSET = 14;
// How near, in screen px, a piece must be held to an arrow to be put on it.
const SPLICE_NEAR = 10;

// Whether the row `row` is the carried piece itself: a node's row, or a container's slot.
const carried = (row, piece) =>
  piece.kind === "node"
    ? row.dataset.graphNode === piece.id
    : piece.kind === "container" && row.dataset.graphSlot === piece.id;

export const Pieces = {
  // A press that would start carrying a part or an entry on a page that only watches: moved past
  // TRAVEL it says so once (`data-note-watching`, who holds the draft), so the drag is not
  // swallowed without a word. A press that stays put is a choosing and is the server's.
  watchDown(event) {
    if (event.button !== 0) return;
    const [startX, startY] = [event.clientX, event.clientY];

    const move = (moved) => {
      if (Math.hypot(moved.clientX - startX, moved.clientY - startY) < TRAVEL) return;
      stop();
      this.note(this.el.dataset.noteWatching);
    };
    const stop = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", stop);
      window.removeEventListener("pointercancel", stop);
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", stop);
    window.addEventListener("pointercancel", stop);
  },

  // Whether this press starts carrying a node or an entry.
  pieceDown(event, el, kind) {
    if (this.el.dataset.editable !== "true") {
      this.watchDown(event);
      return false;
    }
    if (event.button !== 0) return false;
    this.endPiece();

    this.piece = {
      kind,
      el,
      id: kind === "node" ? el.dataset.graphNode : el.dataset.graphEntry,
      from: kind === "node" ? el.closest("[data-card]")?.dataset.id : null,
      startX: event.clientX,
      startY: event.clientY,
      client: [event.clientX, event.clientY],
      moved: false,
      over: null,
      index: null,
      stage: null,
      edge: null,
      ghost: null,
    };

    window.addEventListener("pointermove", this.onPieceMove);
    window.addEventListener("pointerup", this.onPieceUp);
    window.addEventListener("pointercancel", this.onPieceCancel);
    window.addEventListener("keydown", this.onPieceKey);
    return true;
  },

  pieceMove(event) {
    const piece = this.piece;
    if (!piece) return;
    piece.client = [event.clientX, event.clientY];

    if (!piece.moved) {
      if (Math.hypot(event.clientX - piece.startX, event.clientY - piece.startY) < TRAVEL) return;
      piece.moved = true;
      piece.ghost = this.ghost(piece.el);
      piece.el.dataset.lifted = "true";
      this.closeLibrary();
    }

    event.preventDefault();
    this.moveGhost(piece);
    this.pieceTo(piece);
    this.edgeScroll(piece, () => this.pieceTo(piece));
  },

  // Where the piece would land with the pointer where it is: a container and an index among its
  // nodes, the bare stage (an entry only), or nowhere.
  pieceTo(piece) {
    const at = this.stagePoint(...piece.client);
    const inStage = this.overViewport(piece.client);
    const over = inStage ? cardAt({ at, boxes: this.cardBoxes() }) : null;

    this.markDrop(piece, over);
    piece.index = over ? this.indexIn(over, at.y, piece) : null;
    this.drawInsert(over, piece.index, piece);
    const edge =
      !over && inStage && this.el.dataset.editable === "true"
        ? nearestEdge({ at, lines: this.edgeLines(), near: SPLICE_NEAR / this.zoom() })
        : null;
    this.markSplice(piece, edge);

    piece.stage =
      !over && !edge && inStage && piece.kind === "entry"
        ? {
            x: Math.max(8, Math.round(at.x) - GHOST_OFFSET),
            y: Math.max(8, Math.round(at.y) - GHOST_OFFSET),
          }
        : null;
    const viewport = this.viewport();
    if (viewport && piece.stage) viewport.dataset.dropStage = "true";
    else if (viewport) delete viewport.dataset.dropStage;
    this.sayPiece(piece, over, edge);
  },

  // What the release does, in the pill (`./pill.js`): the same `edge`, `over` and `stage` it reads.
  sayPiece(piece, over, edge) {
    let text = null;
    if (edge) text = this.said("splice");
    else if (over)
      text = this.said(piece.kind === "node" ? "move" : "add", { name: this.partName(over) });
    else if (piece.stage) text = this.said("add", { name: this.el.dataset.newName });
    this.pill(piece.client, text);
  },

  edgeLines() {
    return Array.from(this.el.querySelectorAll("path[data-edge]")).map((path) => ({
      id: path.dataset.edge,
      points: readPoints(path.dataset.points),
    }));
  },

  markSplice(piece, edge) {
    if (piece.edge === edge) return;
    if (piece.edge)
      delete this.el.querySelector(`path[data-edge="${CSS.escape(piece.edge)}"]`)?.dataset.splice;
    piece.edge = edge;
    if (!edge) return;
    const path = this.el.querySelector(`path[data-edge="${CSS.escape(edge)}"]`);
    if (path) path.dataset.splice = "true";
  },

  overViewport([x, y]) {
    const viewport = this.viewport();
    if (!viewport) return false;
    const rect = viewport.getBoundingClientRect();
    if (!(rect.right > rect.left)) return true;
    return x >= rect.left && x <= rect.right && y >= rect.top && y <= rect.bottom;
  },

  // What the container `id` holds other than the carried node or container, top to bottom: its node rows and
  // the room it keeps for each container inside it (`data-graph-slot`), with their stage tops and
  // bottoms. An index counts these, so a piece let go under an inner container lands under it.
  rows(id, piece) {
    const card = this.card(id);
    if (!card) return [];
    const stage = this.stage().getBoundingClientRect();
    const zoom = this.zoom();
    const held = ":scope > [data-graph-node], :scope > [data-graph-slot]";
    return Array.from(card.querySelectorAll(held))
      .filter((node) => !carried(node, piece))
      .map((node) => {
        const rect = node.getBoundingClientRect();
        return {
          node,
          top: (rect.top - stage.top) / zoom,
          bottom: (rect.bottom - stage.top) / zoom,
        };
      });
  },

  indexIn(id, y, piece) {
    const rows = this.rows(id, piece);
    return dropIndex(
      rows.map((row) => (row.top + row.bottom) / 2),
      y,
    );
  },

  markDrop(piece, over) {
    if (piece.over === over) return;
    if (piece.over) delete this.card(piece.over)?.dataset.dropTarget;
    piece.over = over;
    if (over) this.card(over).dataset.dropTarget = "true";
  },

  // A line across the container where the piece would go.
  drawInsert(over, index, piece) {
    this.el.querySelectorAll("[data-graph-insert]").forEach((line) => line.remove());
    if (!over) return;
    const card = this.card(over);
    const box = this.box(card);
    const rows = this.rows(over, piece);
    const header = card.querySelector("[data-grip], button")?.getBoundingClientRect();
    const zoom = this.zoom();
    const stage = this.stage().getBoundingClientRect();

    let y;
    if (rows.length === 0) y = header ? (header.bottom - stage.top) / zoom - box.y + 2 : 48;
    else if (index < rows.length) y = rows[index].top - box.y - 4;
    else y = rows[rows.length - 1].bottom - box.y + 4;

    const line = document.createElement("div");
    line.dataset.graphInsert = String(index);
    Object.assign(line.style, {
      position: "absolute",
      left: "10px",
      right: "10px",
      top: `${Math.round(y)}px`,
      height: "2px",
      borderRadius: "2px",
      background: "var(--pb-focus, #4f4bcc)",
      pointerEvents: "none",
      zIndex: "25",
    });
    card.appendChild(line);
  },

  ghost(el) {
    const rect = el.getBoundingClientRect();
    const ghost = el.cloneNode(true);
    ghost.removeAttribute("id");
    ghost.dataset.graphGhost = "";
    for (const attr of Array.from(ghost.attributes)) {
      if (attr.name.startsWith("phx-") || attr.name.startsWith("data-graph-")) {
        if (attr.name !== "data-graph-ghost") ghost.removeAttribute(attr.name);
      }
    }
    Object.assign(ghost.style, {
      position: "fixed",
      left: "0px",
      top: "0px",
      width: `${rect.width || 200}px`,
      margin: "0",
      pointerEvents: "none",
      zIndex: "2147483000",
      opacity: "0.92",
      boxShadow: "0 14px 34px rgba(30,28,24,.18)",
      background: "var(--pb-float, #fff)",
    });
    (el.closest("[data-role='pb-theme']") || document.body).appendChild(ghost);
    return ghost;
  },

  moveGhost(piece) {
    const [x, y] = piece.client;
    piece.ghost.style.transform = `translate(${x - GHOST_OFFSET}px, ${y - GHOST_OFFSET}px)`;
  },

  // A drawer of the library on a tablet closes once a tile is carried out of it.
  closeLibrary() {
    document.getElementById("pb-kind-body")?.removeAttribute("data-open-library");
  },

  pieceUp(event) {
    const piece = this.piece;
    if (!piece) return;
    piece.client = [event.clientX, event.clientY];
    if (piece.moved) this.pieceTo(piece);
    const edge = piece.edge;
    this.endPiece();
    if (!piece.moved) return;

    this.swallow();
    if (edge && piece.kind === "node") {
      this.pushEvent("graph_splice", { edge, node: piece.id });
    } else if (edge) {
      this.pushEvent("graph_insert", { edge, entry: piece.id });
    } else if (piece.over && piece.kind === "node") {
      this.pushEvent("graph_move", { id: piece.id, container: piece.over, index: piece.index });
    } else if (piece.over) {
      this.pushEvent("graph_drop", { entry: piece.id, container: piece.over, index: piece.index });
    } else if (piece.stage) {
      this.pushEvent("graph_drop", { entry: piece.id, x: piece.stage.x, y: piece.stage.y });
    }
  },

  endPiece() {
    const piece = this.piece;
    if (!piece) return;
    this.piece = null;
    piece.ghost?.remove();
    delete piece.el.dataset.lifted;
    if (piece.over) delete this.card(piece.over)?.dataset.dropTarget;
    this.markSplice(piece, null);
    this.dropPill();
    this.el.querySelectorAll("[data-graph-insert]").forEach((line) => line.remove());
    const viewport = this.viewport();
    if (viewport) delete viewport.dataset.dropStage;
    window.removeEventListener("pointermove", this.onPieceMove);
    window.removeEventListener("pointerup", this.onPieceUp);
    window.removeEventListener("pointercancel", this.onPieceCancel);
    window.removeEventListener("keydown", this.onPieceKey);
  },
};
