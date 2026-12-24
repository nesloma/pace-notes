import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { clips, split } from "../scripts/voice/clips.js";
import { WORDINGS, noteFor, phraseFor, warningFor } from "../src/core/notes.js";

const resources = new URL("../ios/PaceNotes/Resources/", import.meta.url);
const list = JSON.parse(readFileSync(new URL("George.json", resources)));

const GRADES = [1, 2, 3, 4, 5, 6];
const SHAPES = [
  { shape: "hairpin", grade: 1, tightGrade: 1 },
  { shape: "square", grade: 1, tightGrade: 1 },
  ...GRADES.map((grade) => ({ grade, tightGrade: grade })),
  ...GRADES.flatMap((from) => GRADES.filter((grade) => grade !== from).map((grade) => (
    { grade: from, tightGrade: Math.min(from, grade), change: { kind: grade < from ? "tightens" : "opens", grade } }))),
];
const REMARKS = [null, "crest", "bump", "narrow", "don’t cut", "junction"];
const LONGEST_GAP = 1000; // metres: how far Pace looks ahead, so no phrase reaches further

/** Every corner there can be, with or without a crest in it. */
const CORNERS = ["L", "R"].flatMap((dir) => [false, true].flatMap((long) => SHAPES.flatMap((shape) =>
  [null, 0].map((crest) => ({ dir, long, entry: 0, exit: 0, crest, ...shape })))));
const CREST = { kind: "crest", entry: 0, exit: 0 };

const SIDES = ["", "sharp ", "bear ", "keep ", "exit "].flatMap((way) => [`${way}left`, `${way}right`]);
/** Every turn there can be. */
const TURNS = [
  ...[...SIDES, "exit", "straight", "back", "finish"].map((way) => ({ way, roundabout: null })),
  ...[...SIDES, "straight", "back"].map((way) => ({ way, roundabout: 0 })),
  ...Array.from({ length: 8 }, (_, i) => ({ way: "left", roundabout: i + 1 })),
].map((turn) => ({ kind: "turn", entry: 0, exit: 0, crest: null, ...turn }));

const after = (gap, note) => ({ ...note, entry: gap, exit: gap, crest: note.crest === 0 ? gap : null });
const assertCovered = (text) => assert.ok(split(text, list), `George cannot say "${text}"`);

test("George can say every note, whatever comes before and after it", () => {
  const one = CORNERS[0];
  for (const wording of WORDINGS) {
    assertCovered(phraseFor([CREST], wording));
    for (const corner of CORNERS) {
      assertCovered(phraseFor([corner], wording, { brief: true }));
      for (const remark of REMARKS) {
        for (const gap of [10, 40, 80, 300]) {
          for (const next of [{ ...one, dir: "L" }, { ...one, dir: "R" }, CREST]) {
            assertCovered(phraseFor([{ ...corner, remark }, after(gap, next)], wording));
          }
          assertCovered(phraseFor([CREST, after(gap, { ...corner, remark })], wording));
        }
      }
    }
  }
});

test("George can say every turn, early and in a phrase", () => {
  for (const turn of TURNS) {
    assertCovered(noteFor(turn, "numeric", { brief: true }));
    for (let metres = 100; metres <= LONGEST_GAP; metres += 50) assertCovered(warningFor(turn, metres));
    for (const gap of [10, 40, 80, 300]) {
      for (const other of [CORNERS[0], CORNERS.at(-1), CREST, ...TURNS]) {
        assertCovered(phraseFor([turn, after(gap, other)], "numeric"));
        assertCovered(phraseFor([other, after(gap, turn)], "descriptive"));
      }
    }
  }
});

test("George can say every distance within a phrase", () => {
  for (let gap = 0; gap <= LONGEST_GAP; gap += 0.5) {
    assertCovered(phraseFor([CREST, after(gap, CORNERS[0])], "numeric"));
  }
});

test("George can say every call of the drives in spec/vectors.json", () => {
  const { drives } = JSON.parse(readFileSync(new URL("../spec/vectors.json", import.meta.url)));
  for (const { calls } of drives) for (const { text } of calls) assertCovered(text);
});

test("phrases are put together from the longest clips, and those that run on", () => {
  const chain = ["left 4+", "over crest+", "into right", "right 5 long"];
  assert.deepEqual(split("left 4 over crest into right 5 long", list), chain);
  assert.deepEqual(split("Left 4, don't cut, into crest", list), ["left 4", "don’t cut", "into crest", "crest"]);
  assert.deepEqual(split("crest, 100, right 1", list), ["crest", "100", "right 1"]);
  assert.equal(split("left 4, old barn", list), null);
  assert.equal(split("left 4, into", list), null);
});

test("the recordings are those on the list, whole and small", () => {
  const wanted = clips().filter((clip) => !clip.isRuler).map((clip) => clip.key);
  assert.deepEqual(Object.keys(list).sort(), wanted.sort());
  let end = 0;
  for (const [key, [start, seconds]] of Object.entries(list).sort((a, b) => a[1][0] - b[1][0])) {
    assert.ok(start >= end, `${key} overlaps the clip before`);
    end = start + seconds;
    // A bad cut shows in its length.
    const words = /^(into|and) /.test(key) ? 1 : key.split(" ").length;
    assert.ok(seconds / words > 0.15 && seconds / words < 1.2, `${key} lasts ${seconds} s`);
  }
  assert.ok(readFileSync(new URL("George.m4a", resources)).length < 4.5e6);
});
