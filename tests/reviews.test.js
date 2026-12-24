import assert from "node:assert/strict";
import { test } from "node:test";
import { gradeForRadius } from "../src/core/corners.js";
import { travel } from "../src/core/geo.js";
import { applyReviews, makeReview, putReview, removeReview, reviewCrests, reviewFor } from "../src/core/reviews.js";

const HOME = [-122.4, 37.8];
const corner = (extra) => ({
  id: "c1", dir: "L", grade: 5, tightGrade: 3, shape: null, change: { kind: "tightens", grade: 3 },
  long: false, angle: 70, radius: 45, entry: 80, apex: 100, exit: 130, at: HOME, heading: 90, ...extra,
});
const hairpin = corner({ grade: 1, tightGrade: 1, shape: "hairpin", change: null, radius: 12 });
const applied = (base, changes) => applyReviews([base], [makeReview(base, changes)])[0];

test("unreviewed corners get defaults and inputs are untouched", () => {
  const corners = Object.freeze([Object.freeze(corner())]);
  assert.deepEqual(applyReviews(corners, []), [
    { ...corner(), reviewed: false, muted: false, remark: null },
  ]);
});

test("a correction survives JSON and follows the place, not the id", () => {
  const stored = JSON.parse(
    JSON.stringify(putReview([], makeReview(corner(), { dir: "R", remark: " by the barn ", muted: true }))),
  );
  const later = corner({ id: "c40", at: travel(HOME, 30, 18), heading: 110 });
  const [result] = applyReviews([later], stored);
  assert.equal(result.dir, "R");
  assert.equal(result.remark, "by the barn");
  assert.equal(result.muted, true);
  assert.equal(result.reviewed, true);
  assert.equal(result.id, "c40");
});

test("distance, heading and the 0/360 wrap decide a match", () => {
  const north = corner({ heading: 350 });
  const reviews = [makeReview(north, { grade: 2 })];
  const hit = (extra) => applyReviews([corner(extra)], reviews)[0].reviewed;
  assert.equal(hit({ heading: 20 }), true);
  assert.equal(hit({ heading: 170 }), false);
  assert.equal(hit({ heading: 350, at: travel(HOME, 0, 30) }), false);
});

test("one review affects only the nearest corner", () => {
  const near = corner({ id: "near", at: travel(HOME, 90, 4) });
  const far = corner({ id: "far", at: travel(HOME, 90, 16) });
  const older = makeReview(corner({ at: travel(HOME, 270, 12) }), { grade: 6 });
  const result = applyReviews([far, near], [makeReview(corner(), { grade: 1 }), older]);
  assert.deepEqual(result.map((c) => c.reviewed), [false, true]);
  assert.equal(result[1].grade, 1);
});

test("both halves of a tight S keep their own reviews", () => {
  const a = corner({ id: "a" });
  const b = corner({ id: "b", dir: "R", at: travel(HOME, 90, 16) });
  let reviews = putReview([], makeReview(a, { remark: "first" }));
  reviews = putReview(reviews, makeReview(b, { remark: "second" }));
  assert.deepEqual(applyReviews([a, b], reviews).map((c) => c.remark), ["first", "second"]);
  assert.deepEqual(applyReviews([a, b], removeReview(reviews, a)).map((c) => c.remark), [null, "second"]);
});

test("a review holds every time the route takes the corner, but not for its other half", () => {
  const first = corner({ id: "lap 1" });
  const second = corner({ id: "lap 2", at: travel(HOME, 0, 1), entry: 5080, apex: 5100, exit: 5130 });
  const other = corner({ id: "other way", dir: "R", at: travel(HOME, 90, 6) });
  const result = applyReviews([first, second, other], [makeReview(first, { muted: true })]);
  assert.deepEqual(result.map((c) => c.muted), [true, true, false]);
});

test("put replaces, reviewFor finds, remove deletes", () => {
  const first = putReview([], makeReview(corner(), { grade: 2 }));
  const second = putReview(first, makeReview(corner({ at: travel(HOME, 0, 5) }), { grade: 4 }));
  assert.equal(first.length, 1);
  assert.equal(second.length, 1);
  assert.equal(reviewFor(second, corner()).changes.grade, 4);
  assert.deepEqual(removeReview(second, corner()), []);
  assert.equal(reviewFor([], corner()), null);
});

test("overrides leave a coherent corner", () => {
  const pick = ({ grade, tightGrade, shape, change }) => [grade, tightGrade, shape, change?.kind ?? null];
  assert.deepEqual(pick(applied(corner(), { grade: 4 })), [4, 3, null, "tightens"]);
  assert.deepEqual(pick(applied(corner(), { grade: 2 })), [2, 2, null, null]);
  assert.deepEqual(pick(applied(corner(), { shape: "hairpin" })), [2, 2, "hairpin", null]);
  assert.deepEqual(pick(applied(corner(), { shape: "square", grade: 1 })), [1, 1, "square", null]);
  assert.deepEqual(pick(applied(hairpin, { grade: 4 })), [4, 4, null, null]);
  assert.deepEqual(pick(applied(hairpin, { shape: null, grade: 3 })), [3, 3, null, null]);
  assert.deepEqual(pick(applied(hairpin, { shape: null })), [1, 1, null, null]);
  const opening = corner({ grade: 2, tightGrade: 2, radius: 30, change: { kind: "opens", grade: 4 } });
  assert.deepEqual(pick(applied(opening, { grade: 3 })), [3, 3, null, "opens"]);
  assert.deepEqual(pick(applied(opening, { grade: 5 })), [5, 5, null, null]);
  for (const base of [corner(), hairpin, opening]) {
    for (let grade = 1; grade <= 6; grade += 1) {
      const result = applied(base, { grade });
      assert.equal(gradeForRadius(result.radius), result.tightGrade);
    }
  }
});

test("bad input is refused readably", () => {
  for (const changes of [
    null, { dir: "left" }, { grade: 0 }, { grade: 2.5 }, { shape: "round" }, { muted: 1 },
    { remark: 5 }, { remark: "x".repeat(81) }, { remark: "a\nb" }, { colour: "red" },
  ]) {
    assert.throws(() => makeReview(corner(), changes), Error);
  }
  assert.equal(makeReview(corner(), { remark: "  " }).changes.remark, null);
});

test("damaged storage is ignored", () => {
  const good = makeReview(corner(), { grade: 1 });
  const junk = [
    null, 7, {}, { at: HOME }, { at: ["a", 1], heading: 1, changes: {} },
    { ...good, changes: null }, { ...good, changes: { grade: "9" } }, { ...good, heading: null },
  ];
  assert.equal(applyReviews([corner()], [...junk, good])[0].grade, 1);
  assert.equal(applyReviews([corner()], junk)[0].reviewed, false);
  assert.equal(applyReviews([corner()], { not: "a list" })[0].reviewed, false);
  assert.equal(putReview(junk, good).length, 1);
});

test("a crest can be turned off, without touching a corner in the same place", () => {
  const crest = { id: "crest1", kind: "crest", entry: 100, exit: 100, at: HOME, heading: 90 };
  let reviews = putReview([], makeReview(corner(), { grade: 2 }));
  reviews = JSON.parse(JSON.stringify(putReview(reviews, makeReview(crest, { muted: true }))));
  assert.equal(reviews.length, 2);
  assert.deepEqual(reviewCrests([crest], reviews), [{ ...crest, muted: true }]);
  assert.equal(reviewCrests([{ ...crest, at: travel(HOME, 0, 60) }], reviews)[0].muted, false);
  assert.deepEqual(applyReviews([corner()], reviews).map((c) => [c.grade, c.muted]), [[2, false]]);
  assert.equal(reviewCrests([crest], removeReview(reviews, crest))[0].muted, false);
  assert.equal(removeReview(reviews, crest).length, 1);
});
