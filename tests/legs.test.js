import test from "node:test";
import assert from "node:assert/strict";
import { distance, travel, turnBetween } from "../src/core/geo.js";
import { joinLegs } from "../src/core/legs.js";
import { buildPath } from "../src/core/path.js";

const START = [-122.4, 45.2];

/** Points at the ends of [metres, compass heading] legs. */
function track(start, ...moves) {
  const points = [start];
  for (const [metres, compass] of moves) points.push(travel(points.at(-1), compass, metres));
  return points;
}
const measure = (points) =>
  points.slice(1).reduce((sum, point, i) => sum + distance(points[i], point), 0);
const reversed = (points) => [...points].reverse();
const near = (actual, expected, slack, what) =>
  assert.ok(Math.abs(actual - expected) <= slack, `${what}: ${actual.toFixed(1)}, not ${expected}`);
/** The sharpest turn within 30 m of road anywhere on the line. */
function sharpest(points) {
  const { headings, s } = buildPath(points);
  let most = 0;
  for (let i = 0; i < headings.length; i += 1) {
    for (let j = i + 1; j < headings.length && s[j] - s[i + 1] < 30; j += 1) {
      most = Math.max(most, Math.abs(turnBetween(headings[i], headings[j])));
    }
  }
  return most;
}

// A 12 km square, driven clockwise. The dead ends hang off its first corner.
const CORNER = travel(START, 0, 3000);
const REST = track(CORNER, [3000, 90], [3000, 180], [3000, 270]);

test("a dead end is cut out, though each way leaves out different points", () => {
  const end = track(CORNER, [120, 0], [200, 20], [90, 35], [150, 20]);
  const out = [START, CORNER, end[1], end[3], end[4]];
  const back = [end[4], end[2], end[1], ...REST];
  // The bend at end[2] is drawn one way only; its straight-line shortcut is under 3 m off.
  assert.ok(measure([...out, ...back]) > 13_000);
  for (const legs of [[out, back], [[...out, ...back.slice(1)]]]) {
    const joined = joinLegs(legs);
    near(measure(joined), 12_000, 5, "length");
    assert.ok(sharpest(joined) < 100);
  }
});

test("a turning circle, or once round the block, goes with its dead end", () => {
  const circle = track(travel(CORNER, 0, 400), ...Array.from({ length: 12 }, (_, i) => [8, i * 30 - 75]));
  const block = track(travel(CORNER, 0, 400), [150, 0], [150, 90], [150, 180], [150, 270]);
  for (const turn of [circle, block]) {
    near(measure(joinLegs([[START, CORNER, ...turn, CORNER, ...REST]])), 12_000, 25, "length");
  }
});

test("a lap of a roundabout goes, but a road that climbs over itself stays", () => {
  const drive = (side) => {
    const ring = Array.from({ length: 20 }, (_, i) => [side, i * 18 + 60]);
    return [START, ...track(CORNER, ...ring, ...ring.slice(0, 6)), ...REST.slice(1)];
  };
  near(measure(joinLegs([drive(4)])), measure(drive(4)) - 80, 1, "length");
  assert.deepEqual(joinLegs([drive(12.5)]), drive(12.5));
});

test("a divided road's other side is the same road at a join", () => {
  const out = [START, CORNER, ...track(CORNER, [300, 0], [300, 5], [300, 0]).slice(1)];
  const back = track(travel(out.at(-1), 270, 14), [300, 180], [300, 185], [286, 180]);
  const joined = joinLegs([out, [...back, ...track(travel(CORNER, 0, 14), [3000, 90]), ...REST.slice(2)]]);
  near(measure(joined), 12_000, 60, "length");
  assert.ok(sharpest(joined) < 120);
});

test("a long run back along a divided road is found without a join", () => {
  const out = [START, CORNER, ...track(CORNER, [900, 0], [900, 8], [900, 0]).slice(1)];
  const back = track(travel(out.at(-1), 270, 12), [900, 180], [900, 188], [888, 180]);
  const joined = joinLegs([[...out, ...back, ...track(travel(CORNER, 0, 12), [3000, 90]), ...REST.slice(2)]]);
  near(measure(joined), 12_000, 60, "length");
});

test("real hairpins stay, however close together their legs", () => {
  for (const width of [9, 14, 22]) {
    const moves = [];
    for (let i = 0; i < 12; i += 1) {
      const [away, home] = i % 2 ? [270, 90] : [90, 270];
      moves.push([180, away], [width / 2, 0], [width / 2, 0], ...(i === 11 ? [[50, home]] : []));
    }
    const climb = track(START, ...moves);
    assert.deepEqual(joinLegs([climb]), climb, `${width} m apart`);
  }
});

test("a hairpin stays wherever two legs happen to join", () => {
  const bend = Array.from({ length: 12 }, (_, i) => [3, i * 15 + 7.5]);
  const road = track(START, [150, 350], [150, 0], ...bend, [150, 180], [150, 190]);
  for (let i = 1; i < road.length - 1; i += 1) {
    assert.deepEqual(joinLegs([road.slice(0, i + 1), road.slice(i)]), road, `joined at ${i}`);
  }
});

test("a U-turn over a median too wide to cut across refuses the loop", () => {
  const out = [START, CORNER, ...track(CORNER, [900, 0], [900, 4]).slice(1)];
  const back = track(travel(out.at(-1), 274, 70), [900, 184], [830, 180]);
  assert.deepEqual(joinLegs([[...out, ...back, ...REST.slice(1)]]), []);
});

test("a loop that leaves home and returns on one road keeps it", () => {
  const lane = track(START, [400, 0]);
  const loop = track(lane[1], [900, 90], [900, 0], [900, 270], [900, 180]);
  const drive = [...lane, ...loop.slice(1), START];
  assert.deepEqual(joinLegs([drive]), drive);
});

test("a figure of eight and a road crossed twice stay", () => {
  const eight = track(START, [1000, 45], [700, 180], [1000, 315], [700, 180]);
  assert.deepEqual(joinLegs([eight]), eight);
});

test("nothing is left of there and back", () => {
  const out = track(START, [700, 0], [800, 30]);
  assert.deepEqual(joinLegs([[...out, ...reversed(out)]]), []);
  assert.deepEqual(joinLegs([out, reversed(out)]), []);
  assert.deepEqual(joinLegs([]), []);
  assert.deepEqual(joinLegs([[START, START]]), []);
});

test("a long drive is quick", () => {
  const points = track(START, ...Array.from({ length: 20_000 }, (_, i) => [8, 40 * Math.sin(i / 9)]));
  const began = performance.now();
  joinLegs([points]);
  const took = performance.now() - began;
  assert.ok(took < 5000, `${took} ms`);
});
