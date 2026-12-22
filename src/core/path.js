import { clamp, distance, heading, offset } from "./geo.js";

/** A polyline measured by `s`, the distance in metres from its start. */
export function buildPath(rawPoints) {
  const points = [];
  for (const point of rawPoints) {
    if (!Number.isFinite(point?.[0]) || !Number.isFinite(point?.[1])) continue;
    if (points.length && distance(points.at(-1), point) < 0.5) continue;
    points.push([point[0], point[1]]);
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
    });
  }
  return feet.filter(
    (foot, i) =>
      foot.lateral <= reach &&
      foot.lateral <= (feet[i - 1]?.lateral ?? Infinity) &&
      foot.lateral < (feet[i + 1]?.lateral ?? Infinity),
  );
}
