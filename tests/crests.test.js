import assert from "node:assert/strict";
import { test } from "node:test";
import { findCorners } from "../src/core/corners.js";
import { confirmCrests, findCrests, heightPoints, joinCrests, pointsBeside } from "../src/core/crests.js";
import { distance, heading, turnBetween } from "../src/core/geo.js";
import { phraseFor } from "../src/core/notes.js";
import { buildPath, placesNear, pointAt } from "../src/core/path.js";
import { applyReviews } from "../src/core/reviews.js";
import { GROUND } from "./ground.js";
import { road } from "./road.js";

const straight = road([[1000]]);

/** The crests of a road, asking `heightAt(s, side)` for heights: side 0 is the route, 1 left of it, 2 right. */
function crestsOf(path, heightAt) {
  const crests = findCrests(path, heightPoints(path).map((_, i) => heightAt(i * 10, 0)));
  const beside = pointsBeside(path, crests).map((point, i) => {
    const { s } = placesNear(path, point, 10).sort((a, b) => a.lateral - b.lateral)[0];
    return heightAt(s, i % 18 < 9 ? 1 : 2);
  });
  return confirmCrests(crests, beside);
}
const places = (crests) => crests.map((crest) => crest.entry);
const found = (heightAt, path = straight) => places(crestsOf(path, heightAt));

/** Heights along a road that climbs, rounds off over `length` metres around 500 m, and falls. Slopes as shares. */
const brow = (up, down, length = 80) => (s) => {
  const t = Math.min(length, Math.max(0, s - 500 + length / 2));
  return up * s + ((down - up) / length) * (t * t) / 2 + (down - up) * Math.max(0, s - 500 - length / 2);
};

/** One of the real roads, driven either way: its path, and its heights as `crestsOf` wants them. */
function real(name, { back = false } = {}) {
  const { points, z, left, right } = GROUND[name];
  const turned = (list) => (back ? [...list].reverse() : list);
  const path = buildPath(turned(points));
  const lines = (back ? [z, right, left] : [z, left, right]).map(turned);
  const heightAt = (s, side) => {
    const at = Math.min(points.length - 1.001, (s / path.length) * (points.length - 1));
    const i = Math.floor(at);
    return lines[side][i] + (lines[side][i + 1] - lines[side][i]) * (at - i);
  };
  return { path, heightAt };
}

test("a crest is where a road that climbed, or was level, drops from view", () => {
  assert.deepEqual(found(brow(0.05, -0.04)), [500]);
  assert.deepEqual(found(brow(0.08, 0)), [500]);
  assert.deepEqual(found(brow(0, -0.08)), [500]);
  const [crest] = crestsOf(straight, brow(0.05, -0.04));
  const { point: at, heading } = pointAt(straight, 500);
  assert.deepEqual(crest, { id: "crest1", kind: "crest", entry: 500, exit: 500, at, heading });
});

test("a hill too gentle to hide anything, a dip, and a climb that only eases are no crests", () => {
  assert.deepEqual(found(brow(0.02, -0.01)), []);
  assert.deepEqual(found(brow(0.05, -0.04, 400)), []);
  assert.deepEqual(found(brow(-0.05, 0.05)), []);
  assert.deepEqual(found(brow(0.12, 0.05)), []);
});

test("the same crests are found driving either way, in real heights too", () => {
  const names = Object.keys(GROUND).filter((name) => name.startsWith("a crest"));
  assert.equal(names.length, 5);
  for (const name of names) {
    const [there, back] = [real(name), real(name, { back: true })];
    const [s, ...others] = found(there.heightAt, there.path);
    assert.deepEqual(others, [], name);
    const [other] = found(back.heightAt, back.path);
    assert.ok(Math.abs(back.path.length - other - s) <= 10, `${name}: ${s}, ${other}`);
  }
});

test("bridges, tunnels, banks and streams under the road are not crests", () => {
  const valley = (width, depth) => (s) => (Math.abs(s - 500) < width / 2 ? 100 - depth : 100);
  const hill = (s) => 100 + Math.max(0, 60 - Math.abs(s - 500) * 0.4);
  for (const height of [() => 100, valley(20, 3), valley(60, 9), valley(200, 30), hill]) {
    assert.deepEqual(found(height), []);
  }
  for (const name of ["a bridge (Angeles Crest)", "a tunnel (Angeles Crest)", "beside a bank (Tail of the Dragon)"]) {
    const { path, heightAt } = real(name);
    assert.deepEqual(found(heightAt, path), [], name);
  }
});

test("a crest must be there on both sides of the line too", () => {
  const crest = brow(0.05, -0.04);
  assert.deepEqual(found((s, side) => (side === 2 ? 0 : crest(s))), []);
  assert.deepEqual(found((s, side) => (side === 1 ? 0.05 * s : crest(s))), []);
  assert.deepEqual(found((s, side) => (side !== 1 ? crest(s) : Math.abs(s - 500) < 10 ? 2 : 0)), [], "a stone in the bank");
  assert.deepEqual(found((s, side) => crest(s) + 3 * side), [500], "a road cut into a slope");
});

test("unknown heights cost only the crests near them", () => {
  const crest = brow(0.05, -0.04);
  assert.deepEqual(found((s) => (s < 300 || s > 700 ? null : crest(s))), [500]);
  assert.deepEqual(found((s) => (s > 500 && s < 580 ? null : crest(s))), []);
  assert.deepEqual(found((s, side) => (side === 1 && s > 540 ? null : crest(s))), []);
  assert.deepEqual(found(() => null), []);
  assert.deepEqual(findCrests(straight, []), []);
  assert.deepEqual(confirmCrests(crestsOf(straight, crest), []), []);
});

test("heights are asked for every 10 m, and then 4 m to the left and right of a crest", () => {
  const points = heightPoints(straight);
  assert.equal(points.length, Math.floor(straight.length / 10) + 1);
  assert.ok(distance(points[7], pointAt(straight, 70).point) < 0.01);
  const crests = findCrests(straight, points.map((_, i) => brow(0.05, -0.04)(i * 10)));
  const beside = pointsBeside(straight, crests);
  assert.equal(beside.length, 18);
  const { point, heading: ahead } = pointAt(straight, 500);
  for (const [i, side] of [[4, -90], [13, 90]]) {
    assert.ok(Math.abs(distance(point, beside[i]) - 4) < 0.01);
    assert.ok(Math.abs(turnBetween(ahead + side, heading(point, beside[i]))) < 0.1);
  }
});

const corner = (id, entry, exit, extra = {}) => ({
  id, dir: "L", grade: 4, tightGrade: 4, shape: null, change: null, long: false, radius: 60,
  entry, apex: (entry + exit) / 2, exit, muted: false, remark: null, reviewed: false, ...extra,
});
const crest = (s, extra) => ({ id: `crest${s}`, kind: "crest", entry: s, exit: s, ...extra });

test("a corner knows the crest in it, or the one that hides it", () => {
  const crestOf = (corners, crests) =>
    joinCrests(corners, crests).filter((note) => note.kind !== "crest").map((note) => note.crest);
  const [a, b] = [corner("a", 300, 360), corner("b", 380, 420)];
  assert.deepEqual(crestOf([a, b], []), [null, null]);
  assert.deepEqual(crestOf([a, b], [crest(250)]), [250, null]);
  assert.deepEqual(crestOf([a, b], [crest(280)]), [280, 280], "it hides both");
  assert.deepEqual(crestOf([a, b], [crest(350)]), [350, 350]);
  assert.deepEqual(crestOf([a, b], [crest(100)]), [null, null]);
  assert.deepEqual(crestOf([{ ...a, muted: true }, b], [crest(330)]), [null, 330]);
  assert.deepEqual(crestOf([a, b], [crest(330, { muted: true })]), [null, null]);
});

test("a crest in a corner is listed with it; any other, or one turned off, on its own in road order", () => {
  const corners = [corner("a", 300, 360), corner("b", 580, 620)];
  const listed = (crests) => joinCrests(corners, crests).map((note) => note.id);
  assert.deepEqual(listed([crest(330), crest(500)]), ["a", "crest500", "b"]);
  assert.deepEqual(listed([crest(330, { muted: true })]), ["a", "crest330", "b"]);
  assert.equal(corners[0].crest, undefined, "the corners themselves are not changed");
});

test("a crest in real heights is called with the real corner behind it", () => {
  const { path, heightAt } = real("a crest just before a right 4 (NC-80)");
  const notes = joinCrests(applyReviews(findCorners(path), []), crestsOf(path, heightAt));
  assert.match(phraseFor(notes, "numeric"), /crest (into|and) right 4/);
});
