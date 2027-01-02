// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

// THE DROP PILL. `PbGraph` (`../pb_graph.js`) mixes these in. While a library entry, a step, a
// group or a line is carried, a small pill beside the pointer says what letting go there does,
// read from the same target the release uses, so it never says one thing and does another:
//
//   * a step or an entry over a group: "Move to Work" or "Add to Work" (the insert line shows
//     where); an entry on the bare stage: "Add to New group 2", the name the new group gets;
//   * a step or an entry on a line: "Insert on this pipe" (the line is outlined);
//   * a group held over another until it is lit: "Put inside Check" (the group is tinted); a group
//     inside another carried off it: "Take it out onto the canvas";
//   * a line over a card that takes it: "Connect to Done" (the port it lands on is ringed); over
//     one that does not: "Can't connect here: " and the kind's reason, red.
//
// The words are the server's (`data-say-*` on the canvas, `{name}` and `{reason}` filled here);
// the pill is `role="status"`, so a screen reader hears it too. A sentence longer than the pill is
// wide goes on over more lines, so it is read whole in every language. It is drawn with inline styles,
// as the insert line is, and goes when the carry ends.

const fill = (template, values) =>
  Object.entries(values).reduce(
    (text, [key, value]) => text.replaceAll(`{${key}}`, value ?? ""),
    template || "",
  );

const TONES = {
  ok: { background: "var(--pb-inverse, #17161a)", color: "var(--pb-on-inverse, #fff)" },
  no: { background: "#b42318", color: "#fff" },
};

export const Pill = {
  // The canvas's sentence `name` (`data-say-<name>`), its blanks filled from `values`.
  said(name, values = {}) {
    const key = `say${name[0].toUpperCase()}${name.slice(1)}`;
    return fill(this.el.dataset[key], values);
  },

  // The name a card or a step goes by on the canvas.
  partName(id) {
    const card = this.card(id);
    if (card) return card.dataset.label || "";
    const node = this.el.querySelector(`[data-graph-node="${CSS.escape(id)}"]`);
    return node?.dataset.label || node?.textContent.trim() || "";
  },

  // The pill at the pointer `client` saying `text`, `tone` "ok" or "no"; no text, no pill.
  pill(client, text, tone = "ok") {
    if (!text) return this.dropPill();
    let pill = this.pillEl;
    if (!pill) {
      pill = document.createElement("div");
      pill.dataset.graphPill = "";
      pill.setAttribute("role", "status");
      pill.setAttribute("aria-live", "polite");
      Object.assign(pill.style, {
        position: "fixed",
        left: "0px",
        top: "0px",
        boxSizing: "border-box",
        width: "max-content",
        maxWidth: "min(280px, calc(100vw - 32px))",
        padding: "4px 10px",
        borderRadius: "12px",
        font: "600 11.5px/1.35 system-ui, sans-serif",
        whiteSpace: "normal",
        overflowWrap: "anywhere",
        pointerEvents: "none",
        zIndex: "2147483001",
        boxShadow: "0 6px 18px rgba(20,18,26,.22)",
      });
      (document.querySelector("[data-role='pb-theme']") || document.body).appendChild(pill);
      this.pillEl = pill;
    }
    if (pill.textContent !== text) pill.textContent = text;
    pill.dataset.tone = tone;
    Object.assign(pill.style, TONES[tone] || TONES.ok);
    pill.style.transform = `translate(${client[0] + 16}px, ${client[1] + 20}px)`;
  },

  dropPill() {
    this.pillEl?.remove();
    this.pillEl = null;
  },
};
