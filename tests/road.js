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

export const road = (segments, options) => buildPath(roadPoints(segments, options));
