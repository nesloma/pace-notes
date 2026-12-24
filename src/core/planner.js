import { rad, turnBetween, travel } from "./geo.js";

/**
 * Choosing roads by their shape. Everything here describes map geometry only;
 * it says nothing about how safe, how fast or how good a road is.
 */

const CURVY = 400; // useful degrees of turn per km that score 63 out of 100
const JUNCTION_WEIGHT = 0.1; // how much a street-corner turn counts

const SAMPLE = 10; // metres between the places compared for retracing
const SAME_ROAD = 5; // metres sideways within which two passes share a road
const PARALLEL = Math.cos(rad(25));
const MIN_GAP = 60; // metres of driving before the same place counts again

const MAX_DETOUR = 1.35; // times the shortest route
const MAX_ROUTE_RETRACED = 0.25;

const ROAD_WINDING = 1.3; // road length compared with the circle it follows
const LOOP_SLACK = 1.2; // times too short or too long that a loop may be
const MAX_LOOP_RETRACED = 0.4;

/** How much bending the route has per km, from 0 (straight) towards 100. */
export function curviness(route) {
  if (!(route.path.length > 0)) return 0;
  let turn = 0;
  for (const corner of route.corners) {
    // A full switchback is the most one corner can offer: no credit for ramps that spiral.
    turn += Math.min(corner.angle, 180) * (isJunctionLike(corner) ? JUNCTION_WEIGHT : 1);
  }
  const turnPerKm = turn / (route.path.length / 1000);
  return Math.round(100 * (1 - Math.exp(-turnPerKm / CURVY)));
}

/** Turning from one street into another, or turning round, rather than a bend in a road. */
function isJunctionLike(corner) {
  if (corner.shape === "hairpin") return corner.radius < 6;
  return corner.radius < 18 && corner.exit - corner.entry < 30;
}

/**
 * Fraction of the path, 0 to 1, on road the path also uses at another time, in
 * either direction. Both passes count, so a pure out-and-back is close to 1.
 */
export function retraced(path) {
  const samples = samplePath(path);
  const size = SAMPLE + SAME_ROAD;
  const key = (column, row) => column * 0x400000 + row;
  const grid = new Map();
  samples.forEach((sample, i) => {
    const cell = key(Math.floor(sample.x / size), Math.floor(sample.y / size));
    if (grid.has(cell)) grid.get(cell).push(i);
    else grid.set(cell, [i]);
  });

  const isRepeated = (a) => {
    const column = Math.floor(a.x / size);
    const row = Math.floor(a.y / size);
    for (let c = column - 1; c <= column + 1; c += 1) {
      for (let r = row - 1; r <= row + 1; r += 1) {
        for (const i of grid.get(key(c, r)) ?? []) {
          if (isSameRoad(a, samples[i])) return true;
        }
      }
    }
    return false;
  };
  return samples.filter(isRepeated).length / samples.length;
}

function isSameRoad(a, b) {
  if (Math.abs(a.s - b.s) < MIN_GAP) return false;
  if (Math.abs(a.east * b.east + a.north * b.north) < PARALLEL) return false;
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  return (
    Math.abs(dx * a.north - dy * a.east) <= SAME_ROAD &&
    Math.abs(dx * a.east + dy * a.north) <= SAMPLE
  );
}

/** Evenly spaced places along the path, on a flat map in metres, with unit directions. */
function samplePath(path) {
  const [originLng, originLat] = path.points[0];
  const metresPerDegree = rad(6_371_008.8);
  const squeeze = Math.cos(rad(originLat));
  const project = (point) => [
    turnBetween(originLng, point[0]) * squeeze * metresPerDegree,
    (point[1] - originLat) * metresPerDegree,
  ];

  const samples = [];
  let next = Math.min(SAMPLE, path.length) / 2;
  for (let i = 0; i < path.points.length - 1; i += 1) {
    if (next >= path.s[i + 1]) continue;
    const [ax, ay] = project(path.points[i]);
    const [bx, by] = project(path.points[i + 1]);
    const span = Math.hypot(bx - ax, by - ay);
    for (; next < path.s[i + 1]; next += SAMPLE) {
      const t = (next - path.s[i]) / (path.s[i + 1] - path.s[i]);
      samples.push({
        s: next,
        x: ax + (bx - ax) * t,
        y: ay + (by - ay) * t,
        east: (bx - ax) / span,
        north: (by - ay) / span,
      });
    }
  }
  return samples;
}

/** Index of the route to offer first. Routes arrive in the provider's order of preference. */
export function pickRoute(routes, preferWinding) {
  if (!preferWinding) return 0;
  const shortest = Math.min(...routes.map((route) => route.path.length));
  let best = 0;
  let bestScore = -1;
  routes.forEach((route, i) => {
    if (route.path.length > shortest * MAX_DETOUR) return;
    const score = curviness(route);
    if (score <= bestScore || retraced(route.path) > MAX_ROUTE_RETRACED) return;
    best = i;
    bestScore = score;
  });
  return best;
}

/**
 * Three places to drive through, in order, on the way round a loop of about
 * `length` metres that leaves from and returns to `start`. The loop lies
 * towards compass `bearing`.
 */
export function loopWaypoints(start, length, bearing) {
  const radius = length / ROAD_WINDING / (2 * Math.PI);
  const centre = travel(start, bearing, radius);
  // Seen from the centre, the start lies at bearing + 180.
  return [270, 0, 90].map((quarter) => travel(centre, bearing + quarter, radius));
}

/**
 * Indices of the loops worth offering, best first. Any length from `min` to `max`
 * metres is as good as another; a little outside is offered, but ranks lower.
 */
export function rankLoops(routes, { min, max }) {
  const ranked = [];
  routes.forEach((route, index) => {
    const { length } = route.path;
    const outside = Math.max(1, min / length, length / max);
    if (!(outside <= LOOP_SLACK)) return;
    const repeated = retraced(route.path);
    if (repeated > MAX_LOOP_RETRACED) return;
    const score = curviness(route) - 200 * Math.log(outside) - 80 * repeated;
    ranked.push({ index, score });
  });
  ranked.sort((a, b) => b.score - a.score || a.index - b.index);
  return ranked.map((entry) => entry.index);
}
