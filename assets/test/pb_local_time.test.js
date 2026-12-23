// SPDX-FileCopyrightText: 2026 Mishka Group contributors <https://github.com/mishka-group/mishka_cms_builder/graphs/contributors>
//
// SPDX-License-Identifier: Apache-2.0

import { describe, expect, test } from "vitest";

import PbHooks, { pbLocalTime, pbLocalized } from "../js/index.js";

// "Saved · 14:05" is the admin's own clock: the server sends UTC, the browser writes it where the
// admin sits. The test runs in UTC unless TZ says otherwise, so it compares with what Intl itself
// gives for the same moment rather than with a fixed string.
describe("a moment in the reader's own clock", () => {
  test("a UTC moment is written as the browser's hours and minutes", () => {
    const iso = "2026-12-01T21:48:00Z";
    const expected = new Intl.DateTimeFormat("en", { hour: "2-digit", minute: "2-digit" }).format(
      new Date(iso),
    );

    expect(pbLocalTime(iso, "en")).toBe(expected);
  });

  test("the page's language writes the digits", () => {
    expect(pbLocalTime("2026-12-01T21:48:00Z", "ar-SA")).toMatch(/[٠-٩]/);
  });

  test("a value that is not a moment leaves the server's text", () => {
    expect(pbLocalTime("not a time", "en")).toBeNull();
    expect(pbLocalTime(null, "en")).toBeNull();
  });
});

describe("PbLocalTime", () => {
  const at = "2026-12-01T21:48:00Z";
  const written = (data, text) => {
    const el = document.createElement("span");
    Object.assign(el.dataset, { at, ...data });
    el.title = "Saved · 21:48";
    el.textContent = text;
    PbHooks.PbLocalTime.mounted.call({ el, write: PbHooks.PbLocalTime.write });
    return el;
  };

  test("the hover title of a sentence says the reader's time too", () => {
    const local = pbLocalTime(at, document.documentElement.lang);
    const el = written({ utc: "21:48" }, "Saved · 21:48");

    expect(el.textContent).toBe(`Saved · ${local}`);
    expect(el.title).toBe(`Saved · ${local}`);
  });

  test("with `data-attr` only that attribute is written", () => {
    const el = written({ utc: "21:48", attr: "title" }, "21:48");

    expect(el.textContent).toBe("21:48");
    expect(el.title).toBe(`Saved · ${pbLocalTime(at, document.documentElement.lang)}`);
  });
});

describe("the time inside a sentence", () => {
  test("only the server's time is put in the reader's", () => {
    expect(pbLocalized("Saved · 21:48", "21:48", "01:18")).toBe("Saved · 01:18");
  });

  test("a sentence without the server's time is left as it is", () => {
    expect(pbLocalized("Saving…", "21:48", "01:18")).toBe("Saving…");
  });

  test("a bare <time> takes the reader's time as its whole text", () => {
    expect(pbLocalized("21:48", undefined, "01:18")).toBe("01:18");
  });
});
