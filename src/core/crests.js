import { travel } from "./geo.js";
import { pointAt } from "./path.js";

/**
 * Crests: places where the road drops out of a driver's sight, from the height of
 * the ground along it. Heights are optional: without them there are no crests and
 * everything else works as before.
 *
 * Survey heights are of bare ground, so a bridge shows the valley under it and a
 * tunnel the hill on top. Nothing is guessed there: a crest counts only where the
 * ground for some way around is as smooth as a road. And as the map can be a few
 * metres out, and the hillside beside a road is not flat, it must also be there
 * on lines a little to the left and right.
 *
 * Crest = { id, kind: "crest", entry, exit, at, heading }: like a corner of no length
 */

const STEP = 10; // metres along the path between heights
const REACH = 5; // steps either side that make up a crest: 50 m
const RISE = 0.83; // metres a crest stands above the line joining the road 50 m before and after, on average:
// a little less than a driver's eyes, so two drivers there would not see each other
const TOO_HIGH = 3; // metres, more than a road is built with in 100 m: a hill with a tunnel in it, or a gully beside it
const LEVEL = 0.02; // steepest slope down before a crest, or up after it. A climb that only eases is none.
const STEEPEST = 0.16; // slope no road keeps up, so that ground is not the road
const CLEAR = 3; // more steps that must be road beyond those

const SIDE = 4; // metres from the route to the lines either side of it
const BESIDE = [-75, -60, -45, -20, 0, 20, 45, 60, 75]; // metres along those lines from a crest
const RISE_NEAR = 0.15; // metres it stands there above the ground 45 m off, or it is only level...
const RISE_FAR = 0.9; // ...and above the ground 60 and 75 m off, or it is only a bump in the bank

const HIDES = 120; // metres after a crest in which a corner cannot be seen until the crest

/** Where to ask for heights: every 10 m of the path. */
export function heightPoints(path) {
  return Array.from({ length: Math.floor(path.length / STEP) + 1 }, (_, i) => pointAt(path, i * STEP).point);
}

/** Places that look like crests, from the heights in metres at `heightPoints`, null where unknown. */
export function findCrests(path, heights) {
  const road = smooth(roadOnly(heights));
  const rises = road.map((z, i) => z - (road[i - REACH] + road[i + REACH]) / 2);
  const isCrest = (rise, i) => {
    if (!(rise >= RISE && rise <= TOO_HIGH)) return false;
    const before = (road[i] - road[i - REACH]) / (REACH * STEP);
    const after = (road[i + REACH] - road[i]) / (REACH * STEP);
    if (before < -LEVEL || after > LEVEL) return false;
    // Of places on one hill only the most prominent counts, or the first of equals.
    return rises.slice(i - REACH, i + REACH + 1).every((other, k) => !(other > rise || (other === rise && k < REACH)));
  };
  return rises.flatMap((rise, i) => (isCrest(rise, i) ? [i * STEP] : [])).map((s, n) => {
    const { point, heading } = pointAt(path, s);
    return { id: `crest${n + 1}`, kind: "crest", entry: s, exit: s, at: point, heading: Math.round(heading) };
  });
}

/** Where to ask for heights to be sure of those crests: 18 points each, beside the road. */
export function pointsBeside(path, crests) {
  return crests.flatMap(({ entry }) =>
    [-90, 90].flatMap((side) =>
      BESIDE.map((along) => {
        const { point, heading } = pointAt(path, entry + along);
        return travel(point, heading + side, SIDE);
      }),
    ),
  );
}

/** The crests that are there on both sides too, from the heights at `pointsBeside`, null where unknown. */
export function confirmCrests(crests, heights) {
  const isThere = (line) => {
    const mean = (...places) =>
      places.reduce((sum, place) => sum + (line[BESIDE.indexOf(place)] ?? NaN), 0) / places.length;
    const top = mean(-20, 0, 20);
    const near = top - mean(-45, 45);
    return near >= RISE_NEAR && near <= TOO_HIGH && top - mean(-75, -60, 60, 75) >= RISE_FAR;
  };
  const line = (n) => heights.slice(n * BESIDE.length, (n + 1) * BESIDE.length);
  return crests.filter((_, n) => isThere(line(2 * n)) && isThere(line(2 * n + 1)));
}

/** Heights with NaN wherever the ground is not, or may not be, the road. */
function roadOnly(heights) {
  // The middle of five forgets a stream under the road, or one bad reading.
  const level = heights.map((_, i) => {
    const near = heights.slice(Math.max(0, i - 2), i + 3).filter((z) => z !== null).sort((a, b) => a - b);
    return near.length < 3 ? NaN : near[near.length >> 1];
  });
  const steep = level.map((z, i) => !(Math.abs(z - (level[i - 1] ?? z)) <= STEEPEST * STEP));
  return level.map((z, i) => (steep.slice(Math.max(0, i - CLEAR), i + CLEAR + 1).includes(true) ? NaN : z));
}

/** Averages over 50 m, the middle counting most. */
function smooth(heights) {
  const weights = [1, 2, 3, 2, 1];
  return heights.map((_, i) => weights.reduce((sum, w, k) => sum + w * (heights[i + k - 2] ?? NaN), 0) / 9);
}

/**
 * Corners and crests as they are called and listed, in road order. Each corner gets
 * `crest`: how far along the path the crest is that is in it, "left 4 over crest",
 * or that hides it, so that it must be told before that crest; or null. A crest in
 * a corner is part of its note and has no place of its own in the list.
 */
export function joinCrests(corners, crests) {
  const called = corners.filter((corner) => !corner.muted);
  const heard = crests.filter((crest) => !crest.muted);
  const isIn = (crest, corner) => crest.entry >= corner.entry && crest.entry <= corner.exit;
  const hides = (crest, corner) => crest.entry < corner.entry && corner.entry - crest.entry <= HIDES;
  const crestOf = (corner) => {
    if (corner.muted) return null;
    return (heard.find((crest) => isIn(crest, corner)) ?? heard.find((crest) => hides(crest, corner)))?.entry ?? null;
  };
  const alone = crests.filter((crest) => crest.muted || !called.some((corner) => isIn(crest, corner)));
  return [...corners.map((corner) => ({ ...corner, crest: crestOf(corner) })), ...alone]
    .sort((a, b) => a.entry - b.entry);
}
