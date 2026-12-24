import { clamp, distance, heading, offset, turnBetween } from "./geo.js";

// Drawn points closer than this are one point: over so short a leg, rounding and
// drawing error turn the heading by anything up to a full reversal.
const MIN_LEG = 2; // metres

// Where separately planned legs are joined, the line can run past the join and
// come back. Two reversals this close together are that, not a road.
const OVERSHOOT = 15; // metres
const REVERSAL = 150; // degrees

const SAME_PLACE = 15; // metres along the path
const TIE = 1e-6; // metres: this close is the same distance, which each engine rounds its own way

/** A polyline measured by `s`, the distance in metres from its start. */
export function buildPath(rawPoints) {
  const points = [];
  for (const point of rawPoints) {
    if (!Number.isFinite(point?.[0]) || !Number.isFinite(point?.[1])) continue;
    if (points.length && distance(points.at(-1), point) < MIN_LEG) continue;
    points.push([point[0], point[1]]);
    dropOvershoot(points);
  }
  if (points.length < 2) throw new RangeError("A path needs at least two distinct points.");

  const s = [0];
  const headings = [];
  for (let i = 1; i < points.length; i += 1) {
    s.push(s[i - 1] + distance(points[i - 1], points[i]));
    headings.push(heading(points[i - 1], points[i]));
  }
  return { points, s, headings, length: s.at(-1) };
}

/** Cuts out an overshoot that the last point has just completed. */
function dropOvershoot(points) {
  const reverses = (i) => {
    const [a, b, c] = [points[i - 1], points[i], points[i + 1]];
    return Math.abs(turnBetween(heading(a, b), heading(b, c))) > REVERSAL;
  };
  let back = points.length - 2; // where the line turns forwards again
  while (back > 1 && reverses(back)) {
    let tip = back;
    let length = 0;
    do {
      length += distance(points[tip], points[tip - 1]);
      tip -= 1;
    } while (tip > 0 && length <= OVERSHOOT && !reverses(tip));
    if (tip === 0 || length > OVERSHOOT) return;
    points.splice(tip, back - tip);
    if (distance(points[tip - 1], points[tip]) < MIN_LEG) points.splice(tip, 1);
    back = points.length - 2;
  }
}

/** Position and heading at distance `at`. */
export function pointAt(path, at) {
  const target = clamp(at, 0, path.length);
  let low = 0;
  let high = path.points.length - 2;
  while (low < high) {
    const middle = (low + high + 1) >> 1;
    if (path.s[middle] <= target) low = middle;
    else high = middle - 1;
  }
  const t = (target - path.s[low]) / (path.s[low + 1] - path.s[low]);
  const a = path.points[low];
  const b = path.points[low + 1];
  return {
    point: [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t],
    heading: path.headings[low],
  };
}

/** The path between two distances, endpoints included. */
export function slice(path, from, to) {
  const inner = path.points.filter((_, i) => path.s[i] > from && path.s[i] < to);
  return [pointAt(path, from).point, ...inner, pointAt(path, to).point];
}

/**
 * Every place on the path that is locally closest to `point` and within
 * `reach` metres. A road that passes nearby twice yields two places.
 */
export function placesNear(path, point, reach) {
  const feet = [];
  for (let i = 0; i < path.points.length - 1; i += 1) {
    const a = offset(point, path.points[i]);
    const b = offset(point, path.points[i + 1]);
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const t = clamp(-(a.x * dx + a.y * dy) / (dx * dx + dy * dy), 0, 1);
    feet.push({
      s: path.s[i] + (path.s[i + 1] - path.s[i]) * t,
      lateral: Math.hypot(a.x + dx * t, a.y + dy * t),
      heading: path.headings[i],
      inside: t > 0 && t < 1,
    });
  }
  // Of neighbouring segments only the nearest counts, unless the point is beside
  // both, far apart along the road: the two legs of a U-turn or a sharp junction.
  const yields = (foot, next) =>
    next && !(foot.inside && Math.abs(next.s - foot.s) > SAME_PLACE);
  return feet.filter((foot, i) => {
    const [before, after] = [feet[i - 1], feet[i + 1]];
    if (foot.lateral > reach) return false;
    if (yields(foot, before) && before.lateral < foot.lateral - TIE) return false;
    return !(yields(foot, after) && after.lateral < foot.lateral - TIE);
  });
}
