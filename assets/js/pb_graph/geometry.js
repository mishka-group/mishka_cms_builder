// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE GRAPH CANVAS'S GEOMETRY: the pure arithmetic `PbGraph` (`../pb_graph.js`) draws a drag with,
// kept apart from the page so it can be tested on its own.

// The zoom, in percent, at which a `w` by `h` stage fits a `vw` by `vh` viewport with `pad` screen
// px to spare on every side, stepped down to a multiple of `step` and kept inside `min`..`max`.
// It never goes below `least` (when given, and inside the range): a stage too big for the view at
// a size its cards can still be read at is shown at that size, and the view scrolls over the rest.
export function fitZoom({ w, h, vw, vh, min, max, step, pad = 0, least = min }) {
  if (!(w > 0 && h > 0 && vw > 2 * pad && vh > 2 * pad)) return null;
  const raw = Math.floor(Math.min((vw - 2 * pad) / w, (vh - 2 * pad) / h) * 100);
  const stepped = Math.floor(raw / step) * step;
  return Math.min(max, Math.max(min, least, stepped));
}

// Where a card lands: its start plus the pointer's travel in stage pixels. Left of or above the
// stage's zero point is a place like any other.
export function landed({ x, y, dx, dy, zoom }) {
  return spot({ x: x + dx / zoom, y: y + dy / zoom });
}

// A stage point in whole pixels, as a place the server takes.
export function spot({ x, y }) {
  return { x: Math.round(x), y: Math.round(y) };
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
    return [
      [x1, y1],
      [mx, y1],
      [mx, y2],
      [x2, y2],
    ];
  }
  const my = Math.round((y1 + y2) / 2);
  return [
    [x1, y1],
    [x1, my],
    [x2, my],
    [x2, y2],
  ];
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

// The zoom, in percent, that `percent` comes to inside `min`..`max`, as a whole number.
export function zoomIn({ percent, min, max }) {
  return Math.min(max, Math.max(min, Math.round(percent)));
}

// The scroll offset that keeps the stage point under the pointer where it is when the zoom goes
// `from` → `to` (both as factors): `scroll` is the viewport's offset on that axis, `offset` the
// pointer's distance from the viewport's edge and `air` the room, in screen px, before the stage.
export function zoomAbout({ scroll, offset, from, to, air = 0 }) {
  return ((scroll + offset - air) / from) * to + air - offset;
}

// The box every `boxes` (`{x, y, w, h}`) fits in, or `null` when there is none.
export function boxOf(boxes) {
  if (boxes.length === 0) return null;
  const x = Math.min(...boxes.map((box) => box.x));
  const y = Math.min(...boxes.map((box) => box.y));
  const right = Math.max(...boxes.map((box) => box.x + box.w));
  const bottom = Math.max(...boxes.map((box) => box.y + box.h));
  return { x, y, w: right - x, h: bottom - y };
}

// The scroll that puts the middle of the stage `box` at the middle of a `vw` by `vh` viewport at
// `zoom`, the stage sitting `air` (`[x, y]`) screen px in: `[left, top]`. On a side the box is too
// long for, its start sits `pad` screen px in instead, so the view opens on its first cards.
export function centreOn({ box, zoom, air, vw, vh, pad = 0 }) {
  const along = (start, size, view) => Math.max(0, start - Math.max(pad, (view - size * zoom) / 2));
  return [
    along(air[0] + box.x * zoom, box.w, vw),
    along(air[1] + box.y * zoom, box.h, vh),
  ];
}

// The scroll that puts the stage point the minimap was pressed at (`fx`, `fy`, its share of the
// map's width and height) at the middle of the view: `[left, top]`.
export function miniScroll({ fx, fy, w, h, zoom, air, vw, vh }) {
  return [air[0] + fx * w * zoom - vw / 2, air[1] + fy * h * zoom - vh / 2];
}

// The minimap's frame of what is in view, in percent of the map: the view's box on a `w` by `h`
// stage at `zoom`, the stage `air` screen px in, clipped to the map.
export function frameOf({ scroll, view, w, h, zoom, air }) {
  const clip = (from, size, whole) => {
    const start = Math.min(Math.max(from, 0), whole);
    const end = Math.min(Math.max(from + size, 0), whole);
    return [(start / whole) * 100, ((end - start) / whole) * 100];
  };
  const [left, width] = clip(scroll[0] - air[0], view[0], w * zoom);
  const [top, height] = clip(scroll[1] - air[1], view[1], h * zoom);
  return { left, top, width, height };
}

// The zoom a wheel's `deltaY` turns `percent` into: a mouse wheel's notch is about a step, a
// trackpad's pinch (a wheel with Ctrl held) moves smoothly.
export function wheelZoom({ percent, deltaY }) {
  return percent * Math.exp(-deltaY * 0.002);
}

// How far a viewport scrolls in one frame with the pointer `at` between its edges `from` and `to`:
// nothing outside the `zone` along each edge, up to `speed` px right at the edge, negative
// towards the start.
export function edgeSpeed({ at, from, to, zone = 40, speed = 18 }) {
  if (to - from <= zone * 2) return 0;
  if (at < from + zone) return -Math.ceil(((from + zone - Math.max(at, from)) / zone) * speed);
  if (at > to - zone) return Math.ceil(((Math.min(at, to) - (to - zone)) / zone) * speed);
  return 0;
}

// Where a dragged card's `box` snaps among the `others`: on each axis, the nearest of its edges
// and centre that comes within `near` px of another card's edge or centre lands on it, and a guide
// line is drawn there across both cards. An axis with no guide snaps to the `grid` when there is
// one. Answers the shift to add to the box and the guides, `{axis, at, from, to}` in stage px.
export function snapTo({ box, others, near = 6, grid = 0 }) {
  const x = closest(box, others, near, "x", "w");
  const y = closest(box, others, near, "y", "h");
  const dx = x ? x.shift : gridShift(box.x, grid);
  const dy = y ? y.shift : gridShift(box.y, grid);
  const moved = { ...box, x: box.x + dx, y: box.y + dy };

  const guides = [];
  if (x) guides.push(guide("x", x, moved, "y", "h"));
  if (y) guides.push(guide("y", y, moved, "x", "w"));
  return { dx, dy, guides };
}

const marks = (box, at, size) => [box[at], box[at] + box[size] / 2, box[at] + box[size]];

function closest(box, others, near, at, size) {
  if (!(near > 0)) return null;
  let best = null;
  for (const other of others) {
    for (const mine of marks(box, at, size)) {
      for (const theirs of marks(other, at, size)) {
        const shift = theirs - mine;
        if (Math.abs(shift) <= near && (!best || Math.abs(shift) < Math.abs(best.shift)))
          best = { shift, at: theirs, other };
      }
    }
  }
  return best;
}

function gridShift(at, grid) {
  return grid > 0 ? Math.round(at / grid) * grid - at : 0;
}

function guide(axis, { at, other }, box, across, size) {
  return {
    axis,
    at: Math.round(at),
    from: Math.min(box[across], other[across]),
    to: Math.max(box[across] + box[size], other[across] + other[size]),
  };
}

// The point of a port on a card's `side`: a side port at `portY` below the card's top (its
// header line) or at the middle of its height when there is none, a top or bottom one at the
// middle of its width.
export function portPoint(box, side, portY = null) {
  const y = portY ?? Math.round(box.h / 2);
  switch (side) {
    case "left":
      return [box.x, box.y + y];
    case "right":
      return [box.x + box.w, box.y + y];
    case "top":
      return [box.x + Math.round(box.w / 2), box.y];
    default:
      return [box.x + Math.round(box.w / 2), box.y + box.h];
  }
}

// The middle of the side of `box` that faces `point`.
export function sideFacing(box, [x, y]) {
  const cx = box.x + box.w / 2;
  const cy = box.y + box.h / 2;
  const dx = (x - cx) / box.w;
  const dy = (y - cy) / box.h;

  if (Math.abs(dx) >= Math.abs(dy)) {
    const side = dx < 0 ? "left" : "right";
    return { side, point: portPoint(box, side) };
  }
  const side = dy < 0 ? "top" : "bottom";
  return { side, point: portPoint(box, side) };
}

// A line out of a port on `side` at `start` to `end`: straight out of the port, then one bend.
export function connectPath(start, side, end) {
  const [x1, y1] = start;
  const [x2, y2] = end;
  if (side === "left" || side === "right") {
    const mx = Math.round((x1 + x2) / 2);
    return [start, [mx, y1], [mx, y2], end];
  }
  const my = Math.round((y1 + y2) / 2);
  return [start, [x1, my], [x2, my], end];
}

// The id, among `ids`, of the card whose box grown by `near` holds the stage point `at`: the one
// whose middle is nearest when several do. `null` when none does.
export function nearestCard({ at, boxes, ids, near }) {
  let best = null;
  for (const id of ids) {
    const box = boxes[id];
    if (!box || !within(at, box, near)) continue;
    const distance = Math.hypot(at.x - (box.x + box.w / 2), at.y - (box.y + box.h / 2));
    if (!best || distance < best.distance) best = { id, distance };
  }
  return best && best.id;
}

// The id of the innermost card under the stage point `at`, or `null`.
export function cardAt({ at, boxes }) {
  let best = null;
  for (const [id, box] of Object.entries(boxes)) {
    if (within(at, box, 0) && (!best || box.w * box.h < best.area))
      best = { id, area: box.w * box.h };
  }
  return best && best.id;
}

function within({ x, y }, box, near) {
  return (
    x >= box.x - near && x <= box.x + box.w + near && y >= box.y - near && y <= box.y + box.h + near
  );
}

// The index among rows whose middles are at `middles` (top to bottom) that a piece let go at `y`
// takes: before the first row whose middle is below it.
export function dropIndex(middles, y) {
  return middles.filter((middle) => middle < y).length;
}

function toSegment({ x, y }, [ax, ay], [bx, by]) {
  const dx = bx - ax;
  const dy = by - ay;
  const length = dx * dx + dy * dy;
  const t = length === 0 ? 0 : Math.max(0, Math.min(1, ((x - ax) * dx + (y - ay) * dy) / length));
  return Math.hypot(x - (ax + t * dx), y - (ay + t * dy));
}

// The id of the line, among `lines` (`[{id, points}]`), whose legs pass within `near` stage px of
// the point `at`: the nearest when several do, `null` when none does.
export function nearestEdge({ at, lines, near = 10 }) {
  let best = null;
  for (const { id, points } of lines) {
    for (let i = 1; i < points.length; i++) {
      const distance = toSegment(at, points[i - 1], points[i]);
      if (distance <= near && (!best || distance < best.distance)) best = { id, distance };
    }
  }
  return best && best.id;
}

// The leg a line turns on, which its bend handle moves: its middle leg, never its first or its
// last (those leave and enter a port). `null` for a line of fewer than three legs.
export function bendLeg(points) {
  if (points.length < 4) return null;
  return Math.min(points.length - 3, Math.max(1, Math.floor((points.length - 1) / 2)));
}

// `points` with leg `index` moved `by` stage px across itself (`axis` `"y"` for a level leg, `"x"`
// for an upright one): its two corners move together and the legs either side stretch to meet it.
export function bendPoints(points, index, axis, by) {
  return points.map(([x, y], i) => {
    if (i !== index && i !== index + 1) return [x, y];
    return axis === "y" ? [x, y + by] : [x + by, y];
  });
}

// The port of `box` nearest the stage point `at` among `sides`, with how far it is:
// `{side, point, distance}`, or `null` when there are no sides.
export function nearestPort({ box, at, sides, portY = null }) {
  let best = null;
  for (const side of sides) {
    const point = portPoint(box, side, portY);
    const distance = Math.hypot(point[0] - at.x, point[1] - at.y);
    if (!best || distance < best.distance) best = { side, point, distance };
  }
  return best;
}

// The scroll `[left, top]` that brings the stage `box` into a `vw` by `vh` view at `zoom` with
// the least travel, `pad` screen px kept round it: an axis it already fits on stays as it is, and
// a box larger than the view shows its top left corner. The stage sits `air` screen px in.
export function revealScroll({ box, zoom, air, scroll, vw, vh, pad = 0 }) {
  const axis = (from, size, at, view) => {
    const start = from - pad;
    const end = from + size + pad;
    if (start >= at && end <= at + view) return at;
    if (end - start > view || start < at) return Math.max(0, start);
    return Math.max(0, end - view);
  };
  return [
    axis(air[0] + box.x * zoom, box.w * zoom, scroll[0], vw),
    axis(air[1] + box.y * zoom, box.h * zoom, scroll[1], vh),
  ];
}
