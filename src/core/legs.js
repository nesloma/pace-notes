import { clamp, distance, heading, offset, turnBetween } from "./geo.js";
import { buildPath, pointAt } from "./path.js";

// Joining separately planned legs into one drive that never turns round.
//
// A leg ignores which way the car arrived, so it often starts back down the same
// road. Drawn there and back, a road is one line, but with different points left
// out each way. On a divided road the two ways are apart, as the legs of a real
// hairpin are, so there it matters where the car turns: at a join where the next
// leg sets off backwards, or where a dead end was just cut out, or before a long
// run back beside the way it came. A real hairpin must never be cut.

const SAME_LINE = 3; // metres between a road drawn one way and the other
const DIVIDED = 30; // metres between the two sides of a divided road
const TURN_ZONE = 50; // metres after turning round in which to expect one
const TURNING = 1500; // metres driven to turn round: a turning circle, or once round a block
const OPPOSITE = 150; // degrees
const ROUNDABOUT = 200; // metres round the largest; more is a road that climbs over itself
const LAP = 20; // metres round the smallest

// Only a divided road runs back this far this close: [metres of road, metres apart].
// The hairpins of the Alps and the Moki Dugway come to 320 and 470 m.
const DIVIDED_RUN = [400, 40];
const WIDE_RUN = [600, 120]; // too far apart to cut and join up
const TURN = 100; // metres to turn round in
const STEP = 20; // metres

/** The legs' points as one line without its U-turns. Empty if that cannot be done. */
export function joinLegs(legs) {
  let points = withoutReturns(legs, setsOffBackwards);
  for (;;) {
    const parts = splitAtUTurn(points, DIVIDED_RUN);
    if (!parts) break;
    const shorter = withoutReturns(parts, () => true);
    if (shorter.length >= points.length) return [];
    points = shorter;
  }
  if (points.length < 2 || splitAtUTurn(points, WIDE_RUN)) return [];
  return withoutLaps(points);
}

/** Whether a leg starts the opposite way to the road so far. */
function setsOffBackwards(kept, leg) {
  const away = (points, from) => points.find((point) => distance(from, point) >= 5);
  const before = away(kept.slice(-20).reverse(), kept.at(-1));
  const after = away(leg, leg[0]);
  if (!before || !after) return false;
  return Math.abs(turnBetween(heading(before, kept.at(-1)), heading(leg[0], after))) >= OPPOSITE;
}

/** Follows the legs, taking back any road that is then driven the other way. */
function withoutReturns(legs, turnsRound) {
  const kept = [];
  for (const leg of legs) {
    let last = leg[0];
    // Metres since the car turned round: at the start of this leg, or at the last cut.
    let since = kept.length && turnsRound(kept, leg) ? 0 : Infinity;
    for (const point of leg) {
      let reach = since <= TURN_ZONE ? DIVIDED : SAME_LINE;
      let end = point;
      since += distance(last, point);
      for (;;) {
        const back = drivenBack(kept, last, point, reach);
        if (!back) break;
        kept.length = back.from + 1;
        reach = DIVIDED;
        since = 0;
        if (back.to) {
          end = back.to;
          break;
        }
      }
      last = point;
      if (!kept.length || distance(kept.at(-1), end) >= 0.5) kept.push(end);
    }
  }
  return kept;
}

/**
 * The latest stretch of `kept` that driving from `last` to `point` goes back
 * over: the index it starts from and, unless the car is past all of it, the
 * place on it that the car has come back to.
 */
function drivenBack(kept, last, point, reach) {
  let road = distance(last, point);
  if (road < 0.5) return null;
  const compass = heading(last, point);
  for (let from = kept.length - 2; from >= 0 && road <= TURNING; from -= 1) {
    const a = kept[from];
    const b = kept[from + 1];
    road += distance(a, b);
    if (Math.abs(turnBetween(compass, heading(a, b))) < OPPOSITE) continue;
    const { t, gap, foot } = project(point, a, b);
    if (t <= 0 && project(a, last, point).gap <= reach) return { from };
    if (t > 0 && t < 1 && gap <= reach) return { from, to: foot };
  }
  return null;
}

/** Cuts out going right round a roundabout, which is left where a dead end began at one. */
function withoutLaps(points) {
  const kept = [];
  for (const point of points) {
    const last = kept.at(-1);
    let end = point;
    let road = last ? distance(last, point) : 0;
    for (let from = kept.length - 2; from >= 0 && road <= ROUNDABOUT; from -= 1) {
      const [a, b] = [kept[from], kept[from + 1]];
      const { gap, foot } = project(point, a, b);
      const turn = Math.abs(turnBetween(heading(last, point), heading(a, b)));
      if (road >= LAP && gap <= SAME_LINE && turn <= 180 - OPPOSITE) {
        kept.length = from + 1;
        end = foot;
        break;
      }
      road += distance(a, b);
    }
    if (!kept.length || distance(kept.at(-1), end) >= 0.5) kept.push(end);
  }
  return kept;
}

/** Where a point lies along a line, 0 at `a` and 1 at `b`, the place on it nearest, and metres to that. */
function project(point, a, b) {
  const line = offset(a, b);
  const to = offset(a, point);
  const t = (to.x * line.x + to.y * line.y) / (line.x ** 2 + line.y ** 2);
  const near = clamp(t, 0, 1);
  return {
    t,
    foot: [a[0] + (b[0] - a[0]) * near, a[1] + (b[1] - a[1]) * near],
    gap: Math.hypot(to.x - line.x * near, to.y - line.y * near),
  };
}

/** The line in two where it turns round and runs back beside itself, or null. */
function splitAtUTurn(points, [run, apart]) {
  let length = 0;
  for (let i = 1; i < points.length; i += 1) length += distance(points[i - 1], points[i]);
  if (length < 2 * run) return null;

  const path = buildPath(points);
  for (let from = 0; from + 2 * run <= path.length; from += STEP) {
    for (let to = from + 2 * run; to <= from + 2 * run + TURN; to += STEP) {
      if (!runsBack(path, from, to, run, apart)) continue;
      const turn = sharpest(path, from + run - TURN, to - run + TURN);
      return [path.points.slice(0, turn + 1), path.points.slice(turn)];
    }
  }
  return null;
}

/** Whether the road on from `from` lies beside the road back from `to`. */
function runsBack(path, from, to, run, apart) {
  // A ladder of hairpins folds up on itself; a divided road gets somewhere.
  if (distance(pointAt(path, from).point, pointAt(path, from + run).point) < run / 2) return false;
  for (let along = 0; along < run; along += TURN) {
    const out = pointAt(path, from + along);
    const back = pointAt(path, to - along);
    if (Math.abs(turnBetween(out.heading, back.heading)) < OPPOSITE) return false;
    if (distance(out.point, back.point) > apart) return false;
  }
  return true;
}

function sharpest(path, from, to) {
  let best = 1;
  let most = -1;
  for (let i = 1; i < path.headings.length; i += 1) {
    const turn = Math.abs(turnBetween(path.headings[i - 1], path.headings[i]));
    if (path.s[i] < from || path.s[i] > to || turn <= most) continue;
    best = i;
    most = turn;
  }
  return best;
}
