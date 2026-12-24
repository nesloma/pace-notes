import { deg, travel } from "../src/core/geo.js";
import { buildPath } from "../src/core/path.js";

/** A small seeded generator of numbers in [0, 1). */
export function randomFrom(seed) {
  let state = (seed * 7919 + 1) % 2147483647;
  const next = () => (state = (state * 16807) % 2147483647) / 2147483647;
  next();
  return next;
}

/** The [length, radius] segment that turns by `degrees`. Positive turns right. */
export const arc = (radius, degrees) => [
  (radius * Math.abs(degrees) * Math.PI) / 180,
  radius * Math.sign(degrees),
];

/**
 * Points along a road made of [length, signed radius] segments; no radius means
 * straight. Like real map data, a straight is just its two ends however long it
 * is, while arcs get a vertex about every `spacing` metres. `straightSpacing`
 * adds vertices to straights. `jitter` moves each vertex up to that many metres
 * sideways.
 */
export function roadPoints(
  segments,
  { spacing = 8, straightSpacing = Infinity, jitter = 0, seed = 1, start = [-121.06, 39.22], heading = 0 } = {},
) {
  const points = [start];
  const headings = [heading];
  let compass = heading;
  for (const [length, radius] of segments) {
    const pieces = radius
      ? Math.max(2, Math.round(length / spacing))
      : Math.max(1, Math.round(length / straightSpacing));
    const turn = radius ? length / pieces / radius : 0;
    const chord = radius ? 2 * radius * Math.sin(turn / 2) : length / pieces;
    for (let i = 0; i < pieces; i += 1) {
      points.push(travel(points.at(-1), compass + deg(turn / 2), chord));
      compass += deg(turn);
      headings.push(compass);
    }
  }
  if (!jitter) return points;
  const random = randomFrom(seed);
  return points.map((point, i) => travel(point, headings[i] + 90, jitter * (2 * random() - 1)));
}

/**
 * The same road as a careless map draws it: irregular spacing, `noise` metres of
 * error, coordinates cut to `decimals`, and here and there a point drawn twice.
 */
export function messyPoints(segments, { spacing = 4, noise = 0.4, decimals = 5, seed = 1, ...options } = {}) {
  const random = randomFrom(seed + 100);
  const drawn = roadPoints(segments, { spacing, ...options });
  const points = [];
  drawn.forEach((point, i) => {
    const isEnd = i === 0 || i === drawn.length - 1;
    if (!isEnd && random() < 0.3) return;
    for (let copies = random() < 0.1 ? 2 : 1; copies > 0; copies -= 1) {
      const moved = travel(point, 360 * random(), noise * random());
      points.push(moved.map((value) => Number(value.toFixed(decimals))));
    }
  });
  return points;
}

export const road = (segments, options) => buildPath(roadPoints(segments, options));

/**
 * A road with directions: segments as for `roadPoints`, and between them what to do
 * there. Gives its points and, like a maps service, steps that each end at a junction.
 */
export function directed(parts, options = {}) {
  const segments = parts.filter((part) => typeof part !== "string");
  const points = roadPoints(segments, options);
  const steps = [];
  let from = 0;
  let count = 0;
  for (const part of [...parts, "Arrive at the destination"]) {
    if (typeof part === "string") {
      const to = roadPoints(segments.slice(0, count), options).length - 1;
      steps.push({ text: part, points: points.slice(from, to + 1) });
      from = to;
    } else count += 1;
  }
  return { points, steps };
}
