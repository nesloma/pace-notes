import assert from "node:assert/strict";
import { test } from "node:test";
import { WORDINGS, noteFor, phraseFor, roundMetres, speechSeconds } from "../src/core/notes.js";

const corner = (extra) => ({
  dir: "L", grade: 4, tightGrade: extra?.grade ?? 4, shape: null, change: null, long: false,
  entry: 0, exit: 30, remark: null, ...extra,
});
const tightening = corner({ change: { kind: "tightens", grade: 2 }, tightGrade: 2, long: true });

test("numeric notes", () => {
  assert.equal(noteFor(tightening, "numeric"), "left 4 tightens 2 long");
  assert.equal(noteFor(corner({ dir: "R", shape: "hairpin", grade: 1 }), "numeric"), "right hairpin");
  assert.equal(noteFor(corner({ shape: "square", grade: 1 }), "numeric"), "left square");
  assert.equal(noteFor(corner({ remark: "past the barn" }), "numeric"), "left 4, past the barn");
});

test("descriptive notes", () => {
  assert.equal(noteFor(tightening, "descriptive"), "left open tightens to tight long");
  assert.equal(noteFor(corner({ grade: 1 }), "descriptive"), "left very tight");
  assert.equal(noteFor(corner({ grade: 6 }), "descriptive"), "left very gentle");
});

test("brief notes keep only direction and the tightest part", () => {
  assert.equal(noteFor({ ...tightening, remark: "bumpy" }, "numeric", { brief: true }), "left 2");
  assert.equal(noteFor(tightening, "descriptive", { brief: true }), "left tight");
  assert.equal(noteFor(corner({ shape: "hairpin", grade: 1 }), "numeric", { brief: true }), "left hairpin");
});

test("no wording suggests a speed", () => {
  for (const wording of WORDINGS) {
    for (let grade = 1; grade <= 6; grade += 1) {
      assert.doesNotMatch(noteFor(corner({ grade }), wording), /fast|flat|slow|safe|undefined/);
    }
  }
});

test("corners are linked by the gap between them", () => {
  const link = (gap, remark = null) =>
    phraseFor([corner({ remark }), corner({ dir: "R", entry: 30 + gap, exit: 900 })], "numeric");
  assert.equal(link(-5), "left 4 into right 4");
  assert.equal(link(20), "left 4 into right 4");
  assert.equal(link(50), "left 4 and right 4");
  assert.equal(link(64), "left 4, 60, right 4");
  assert.equal(link(97), "left 4, 100, right 4");
  assert.equal(link(130), "left 4, 150, right 4");
  assert.equal(link(10, "crest"), "left 4, crest, into right 4");
  assert.equal(link(64, "crest"), "left 4, crest, 60, right 4");
});

test("crests are part of a corner's note, or an item of their own in the order of the road", () => {
  const left = corner({ entry: 300, exit: 360 });
  const over = { ...left, crest: 330 };
  assert.equal(noteFor({ ...over, long: true }, "numeric"), "left 4 long over crest");
  assert.equal(noteFor({ ...over, remark: "Crest, narrow" }, "numeric"), "left 4, Crest, narrow");
  assert.equal(noteFor(over, "numeric", { brief: true }), "left 4");
  assert.equal(noteFor({ ...left, crest: 250 }, "numeric"), "left 4", "it only hides the corner");

  const crest = (s) => ({ kind: "crest", entry: s, exit: s });
  const said = (...notes) => phraseFor(notes, "numeric");
  assert.equal(said(crest(100)), "crest");
  assert.equal(said(crest(290), left), "crest into left 4");
  assert.equal(said(crest(260), left), "crest and left 4");
  assert.equal(said(crest(200), left), "crest, 100, left 4");
  assert.equal(said(left, crest(375)), "left 4 into crest");
  assert.equal(said(over, corner({ dir: "R", entry: 370, exit: 400 })), "left 4 over crest into right 4");
});

test("distances are rounded to 10 m up close and to 50 m beyond", () => {
  assert.deepEqual([4, 44, 45, 94, 95, 100, 124, 125, 980].map(roundMetres), [0, 40, 50, 90, 100, 100, 100, 150, 1000]);
});

test("speech estimates are plausible", () => {
  assert.equal(speechSeconds(""), 0);
  assert.ok(speechSeconds("left 4") > 0.5 && speechSeconds("left 4") < 1);
  const long = speechSeconds("left 4 tightens 2 long");
  assert.ok(long > 1.2 && long < 2.2);
  assert.ok(speechSeconds("150") > speechSeconds("left") + 0.5);
  assert.ok(speechSeconds("1200") > speechSeconds("60"));
});
