// Known inputs with the engine's exact answers. A port (iOS) passes when it
// gives the same answers. Run: npm run vectors, and review the diff.
import { writeFileSync } from "node:fs";
import { findCorners } from "../src/core/corners.js";
import { confirmCrests, findCrests, heightPoints, joinCrests, pointsBeside } from "../src/core/crests.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { Drive } from "../src/core/drive.js";
import { deg, travel } from "../src/core/geo.js";
import { joinLegs } from "../src/core/legs.js";
import { noteFor, speechSeconds, warningFor, WORDINGS } from "../src/core/notes.js";
import { buildPath, placesNear } from "../src/core/path.js";
import { applyReviews, makeReview, reviewCrests } from "../src/core/reviews.js";
import { SimCar } from "../src/core/sim.js";
import { findTurns, joinTurns, readDirection } from "../src/core/turns.js";
import { GROUND } from "../tests/ground.js";
import { arc, directed, messyPoints, roadPoints } from "../tests/road.js";

const ROADS = {
  "hairpin after a two-point straight": [[300], arc(15, -178), [120]],
  "S-bend": [[150], arc(35, 70), arc(35, -70), [150]],
  "tightens then opens": [[150], arc(110, 45), arc(28, 60), [200], arc(28, -60), arc(110, -45), [150]],
  "gentle road, nothing to say": [[300], arc(900, 25), [300]],
  "corners at the start line": [[15], arc(20, 70), [12], arc(30, -60), [400], arc(12, 170), [200]],
  "corners a little after the start": [[15], arc(20, 70), [60], arc(30, -40), [15], arc(20, 60), [300]],
  // Each second corner is told apart from its first, or shares its phrase, by a fraction of a second.
  "corners in pairs": [
    [200], arc(154, 24), [26], arc(23, -66), [200], arc(96, -29), [86], arc(19, 78),
    [200], arc(100, -20), [34], arc(35, 75), [200], arc(130, -21), [32], arc(70, 80), [150],
  ],
};

const OUT = [[400], arc(60, 70), [150], arc(20, -90), [250], arc(45, 60), [300]];
const BACK = [...OUT].reverse().map(([length, radius]) => (radius ? [length, -radius] : [length]));

/** Roads with the faults of real map data: name to points. */
const FAULTY = {
  "messy: uneven spacing, doubled points, five decimals": messyPoints(
    [
      [200], arc(15, 90), [120], arc(12, -180), [150], arc(40, 70), [100], arc(70, -80), [300],
      arc(25, 60), arc(25, -60), [200],
    ],
    { spacing: 6, straightSpacing: 60, seed: 3 },
  ),
  "two legs joined with an overshoot, then a lane shift and a staggered junction": track(
    [200, 0], [9, 0], [9, 180], [150, 0], [10.5, 18], [150, 0], [12, 90], [100, 0], [2.5, 60],
  ),
  "out and back, turning round on the spot": outAndBack(),
};

/** Points at the ends of [metres, compass heading] legs. */
function track(...legs) {
  return trackFrom([-121.06, 39.22], ...legs);
}

function trackFrom(start, ...legs) {
  const points = [start];
  for (const [metres, compass] of legs) points.push(travel(points.at(-1), compass, metres));
  return points;
}

function outAndBack() {
  const out = roadPoints(OUT);
  const compass = OUT.reduce((sum, [length, radius]) => sum + (radius ? deg(length / radius) : 0), 0);
  return [...out, ...roadPoints(BACK, { start: out.at(-1), heading: compass + 180 }).slice(1)];
}

/** Separately planned legs with U-turns between or in them: name to legs. */
function turningLegs() {
  const home = track([2000, 0]);
  const [, corner] = home;
  const rest = trackFrom(corner, [2000, 90], [2000, 180], [2000, 270]);
  const end = trackFrom(corner, [120, 0], [200, 20], [90, 35], [150, 20]);
  const side = trackFrom(corner, [900, 0], [900, 8], [900, 0]);
  const otherSide = trackFrom(travel(side[3], 270, 12), [900, 180], [900, 188], [888, 180]);
  const on = [travel(corner, 0, 12), ...rest.slice(1)];
  const ring = Array.from({ length: 20 }, (_, i) => [4, i * 18 + 60]);
  const hairpins = track(
    [180, 90], [5, 0], [5, 0], [180, 270], [5, 0], [5, 0], [180, 90], [5, 0], [5, 0], [180, 270],
  );
  return {
    "a dead end, with different points left out each way": [
      [...home, end[1], end[3], end[4]], [end[4], end[2], end[1], ...rest],
    ],
    "once round the block": [
      [...home, ...trackFrom(corner, [400, 0], [150, 0], [150, 90], [150, 180], [150, 270]).slice(1), ...rest],
    ],
    "a lap of a roundabout": [[...home.slice(0, 1), ...trackFrom(corner, ...ring, ...ring.slice(0, 6)), ...rest.slice(1)]],
    "a divided road, turning at the join": [[...home, ...side.slice(1)], [...otherSide, ...on]],
    "a divided road, turning far from a join": [[...home, ...side.slice(1), ...otherSide, ...on]],
    "hairpins 10 m apart, which stay": [hairpins],
    "legs that join just before a hairpin, which stays": [hairpins.slice(0, 5), hairpins.slice(4)],
    "a U-turn over a wide median, which refuses the loop": [
      [...home, ...side.slice(1), ...trackFrom(travel(side[3], 270, 70), [900, 180], [900, 188], [830, 180]), ...rest.slice(1)],
    ],
    "there and back, which leaves nothing": [end, [...end].reverse()],
  };
}

const roundTo = (value, places) => (value === null ? null : Number(value.toFixed(places)));
const roundPoint = (point) => point.map((value) => roundTo(value, 7));

function describe(points) {
  const corners = applyReviews(findCorners(buildPath(points)), []);
  return corners.map((corner) => ({
    ...corner,
    at: roundPoint(corner.at),
    notes: Object.fromEntries(WORDINGS.map((wording) => [wording, noteFor(corner, wording)])),
  }));
}

/**
 * Crests from the heights of real ground along and beside a road, the last of
 * them turned off by the driver. Heights are unknown for `gap` metres at each end.
 */
function crestLog(name, { points, z, left, right }, { back = false, gap = 0 } = {}) {
  const turned = (list) => (back ? [...list].reverse() : list);
  const path = buildPath(turned(points));
  const [along, ...sides] = (back ? [z, right, left] : [z, left, right]).map(turned);
  const heightAt = (heights, s) => {
    const at = Math.min(heights.length - 1.001, (s / path.length) * (heights.length - 1));
    const i = Math.floor(at);
    return roundTo(heights[i] + (heights[i + 1] - heights[i]) * (at - i), 2);
  };
  const isKnown = (s) => s >= gap && s <= path.length - gap;
  const heights = heightPoints(path).map((_, i) => (isKnown(i * 10) ? heightAt(along, i * 10) : null));
  const found = findCrests(path, heights);
  const askedBeside = pointsBeside(path, found);
  const heightsBeside = askedBeside.map((point, i) => {
    const [{ s }] = placesNear(path, point, 10).sort((a, b) => a.lateral - b.lateral);
    return heightAt(sides[Math.floor(i / 9) % 2], s);
  });
  const crests = confirmCrests(found, heightsBeside);
  const corners = applyReviews(findCorners(path), []);
  const list = (notes) =>
    notes.map((note) => ({ id: note.id, crest: note.crest ?? null, note: noteFor(note, "numeric") }));
  const review = crests.length ? makeReview(crests.at(-1), { muted: true }) : null;
  const plain = (crest) => ({ ...crest, at: roundPoint(crest.at) });
  return {
    name,
    points: turned(points),
    heights,
    found: found.map(plain),
    askedBeside: askedBeside.map(roundPoint),
    heightsBeside,
    crests: crests.map(plain),
    notes: list(joinCrests(corners, reviewCrests(crests, []))),
    review: review && { ...review, at: roundPoint(review.at) },
    notesReviewed: review && list(joinCrests(corners, reviewCrests(crests, [review]))),
  };
}

/** Made-up ground: hills that are no crests, as they are too high along the road or beside it, and one that is. */
function hills() {
  const points = Array.from({ length: 151 }, (_, i) => travel([-121.06, 39.22], 0, i * 10));
  const climb = (i, slope, n) => slope * (200 - Math.min(200, Math.abs(i * 10 - 300 - 450 * n)));
  const line = (...slopes) => points.map((_, i) => slopes.reduce((sum, slope, n) => sum + climb(i, slope, n), 0));
  return { points, z: line(0.1, 0.05, 0.05), left: line(0.1, 0.1, 0.05), right: line(0.1, 0.05, 0.05) };
}

/** Routes with directions: name to the legs they were planned as, and the points of the route itself. */
function directedRoads() {
  const town = directed([
    [70], "Turn left onto Oak St", arc(8, -90), [90], "Turn right onto Elm St", arc(8, 90), [500],
    "Take a slight right turn onto Hill Rd", arc(300, 14), [300], arc(40, 70), [60], arc(30, -80), [240],
    "At the roundabout, take the second exit onto Lake Rd toward Town", arc(25, 30), arc(18, -60), [400],
    "Keep left onto Lake Rd", arc(45, -70), [350], "Take exit 9 onto US-1", arc(90, 30), [700],
    arc(12, 90), "Turn right onto Pine St", [200], arc(35, -60), [150], "Prepare to park your car near Pine St", [40],
  ]);
  const ring = directed([
    [500], arc(25, 40), arc(18, -100), "At the roundabout, continue onto Elm St", arc(20, 60), [900],
    "Continue onto High St", [300], "Take a sharp left turn", arc(9, -150), [450],
    "Turn left onto Oak St", arc(12, -45), "Turn left onto Ash St", arc(12, -45), [250],
  ]);
  // Right into a dead end, back, and straight over. Then past a junction, back, and left at it.
  const first = directed([[600], "Turn right onto Side Rd", arc(8, 90), [300]]);
  const next = directed([[300], [500], "Turn right onto Elm St", arc(8, 90), [400]], { start: first.points.at(-1), heading: 270 });
  const last = directed([[150], "Turn left onto Fir St", arc(8, -90), [500]], { start: next.points.at(-1), heading: 180 });
  const loop = [first, next, last];
  return {
    "a town, a fork, a roundabout and an exit": { legs: [town.steps], points: town.points },
    "straight over a roundabout, and two steps on one bend": { legs: [ring.steps], points: ring.points },
    "a loop with its U-turns cut out": {
      legs: loop.map(({ steps }) => steps), points: joinLegs(loop.map(({ points }) => points)),
    },
  };
}

function turnLog(name, { legs, points }) {
  const plain = legs.map((steps) => steps.map((step) => ({ text: step.text, points: step.points.map(roundPoint) })));
  const route = points.map(roundPoint);
  const path = buildPath(route);
  const corners = applyReviews(findCorners(path), []);
  const turns = findTurns(path, corners, plain);
  return {
    name,
    points: route,
    legs: plain,
    turns: turns.map((turn) => ({
      ...turn, at: roundPoint(turn.at), note: noteFor(turn, "numeric"), early: warningFor(turn, 420),
    })),
    notes: joinTurns(joinCrests(corners, []), turns).map((note) => note.id),
  };
}

const DIRECTIONS = [
  "", "Mind the sheep", "Turn left onto Oak St", "Take a slight right turn onto Cañada Ln", "Take a sharp left turn",
  "Keep right onto AR-23 toward Huntsville, Eureka Springs", "Take exit 9 onto Alt US-74 E, US-74-A East toward Knoxville",
  "Take the exit on the left", "Take the ramp onto I-280 South", "Continue onto S Main St", "Make a U-turn", "Take a right",
  "At the roundabout, take the third exit onto River Rd", "At the roundabout, turn left onto Bolton Rd",
  "At the traffic circle, continue onto Elm St toward City Centre, Long and Short Stay",
];

const crestAt = (s) => ({ id: `crest${s}`, kind: "crest", entry: s, exit: s });

/**
 * A drive at 10 ticks a second. The voice is busy as long as each phrase takes,
 * or always if it is `stuck`. The car waits `stop.seconds` at `stop.s`, and other traffic
 * may `cap` its speed. From `detour.from` to `detour.to` it is beside the route, and then
 * at `detour.back`.
 */
function driveLog(
  name, road, points, { noise = 0, alter = (fix) => fix, crests, turns, stop, cap, detour, stuck = false } = {},
) {
  const path = buildPath(points);
  const corners = applyReviews(findCorners(path), []);
  const route = {
    name, kind: "demo", path, duration: null, corners, crests: crests?.map(crestAt),
    turns: turns && findTurns(path, corners, turns),
  };
  const car = new SimCar(route, { noise, seed: 7 });
  const drive = new Drive(route);
  const fixes = [];
  const calls = [];
  const statuses = [];
  const next = [];
  const busy = []; // [first, last] tick of each time the voice is busy, in seconds
  let quietAt = 0;
  let truth = car.step(0.1);
  let waited = 0; // ticks
  let isBack = false;
  for (let tick = 0; tick < 10_000; tick += 1) {
    const time = tick / 10;
    if (stop && truth.s >= stop.s && waited < stop.seconds * 10) {
      waited += 1;
      car.speed = 0;
      truth.speed = 0;
    } else if (tick) {
      const most = cap?.(truth.s, time) ?? Infinity;
      car.speed = Math.min(car.speed, most);
      truth = most > 0 ? car.step(0.1) : { ...truth, speed: 0 };
    }
    if (detour && !isBack && truth.s >= detour.to) {
      isBack = true;
      car.s = detour.back;
      truth = car.step(0);
    }
    const isAside = detour && !isBack && truth.s >= detour.from;
    let fix = null;
    if (tick % 10 === 0) {
      const point = isAside ? travel(truth.fix.point, 90, 400) : truth.fix.point;
      const raw = alter({ ...truth.fix, point, time, speed: truth.speed }, truth.s);
      if (raw) {
        fix = { ...raw, point: roundPoint(raw.point), speed: roundTo(raw.speed, 2), heading: roundTo(raw.heading, 1) };
        fixes.push(fix);
      }
    }
    const isBusy = stuck || time < quietAt;
    if (isBusy && busy.at(-1)?.[1] === (tick - 1) / 10) busy.at(-1)[1] = time;
    else if (isBusy) busy.push([time, time]);
    const view = drive.step({ time, fix, busy: isBusy });
    if (view.say) {
      calls.push({ time, s: Math.round(view.s), text: view.say.text });
      quietAt = time + speechSeconds(view.say.text);
    }
    if (view.status !== statuses.at(-1)?.status) statuses.push({ time, status: view.status });
    if (tick % 100 === 0 && view.next.length) {
      const corners = view.next.map(({ corner, distance, crest, called }) => (
        { id: corner.id, distance: Math.round(distance), crest: roundTo(crest, 0), called }));
      next.push({ time, corners });
    }
    if (view.status === "finished" || truth.finished) break;
  }
  return { name, road, crests: crests ?? [], fixes, busy, calls, statuses, next };
}

export function vectors() {
  const demo = demoPoints().map(roundPoint);
  const faulty = Object.entries(FAULTY).map(([name, points]) => [name, points.map(roundPoint)]);
  const [[messyName, messy], , [thereName, there]] = faulty;
  const startName = "corners at the start line";
  const start = roadPoints(ROADS[startName]).map(roundPoint);
  const [soonName, pairsName] = ["corners a little after the start", "corners in pairs"];
  const [soon, pairs] = [soonName, pairsName].map((name) => roadPoints(ROADS[name]).map(roundPoint));
  const silent = (fix) => ({ ...fix, speed: null, heading: null });
  const bend = findCorners(buildPath(demo))[0];
  const directions = Object.entries(directedRoads()).map(([name, road]) => turnLog(name, road));
  const [town, ring, loop] = directions;
  const review = makeReview(bend, { grade: 1, shape: null, remark: "gravel" });
  return {
    about:
      "Drives: 10 ticks per second from time 0; each fix is delivered on the tick matching its time; the voice is busy from the first to the last tick of each pair; next is the corners shown, every 10 s; crests are where they are along the road, which is the one of that name under corners, or under turns with its turns. Crests: heights are at heightPoints and heightsBeside at askedBeside.",
    corners: [
      ...Object.entries(ROADS).map(([name, segments]) => {
        const points = roadPoints(segments).map(roundPoint);
        return { name, points, corners: describe(points) };
      }),
      ...faulty.map(([name, points]) => ({ name, points, corners: describe(points) })),
      { name: "demo stage", points: demo, corners: describe(demo) },
    ],
    legs: Object.entries(turningLegs()).map(([name, exact]) => {
      const legs = exact.map((points) => points.map(roundPoint));
      return { name, legs, points: joinLegs(legs).map(roundPoint) };
    }),
    review: {
      road: "demo stage",
      review,
      note: noteFor(applyReviews(findCorners(buildPath(demo)), [review])[0], "numeric"),
    },
    crests: [
      ...Object.entries(GROUND).map(([name, ground]) => crestLog(name, ground)),
      ...Object.entries(GROUND)
        .slice(0, 2)
        .map(([name, ground]) => crestLog(`${name}, the other way, unknown at the ends`, ground, { back: true, gap: 60 })),
      crestLog("made-up hills, two of them too high", hills()),
    ],
    directions: DIRECTIONS.map((text) => ({ text, says: readDirection(text) })),
    turns: directions,
    drives: [
      driveLog("clean", "demo stage", demo),
      driveLog("noisy, with a tunnel", "demo stage", demo, {
        noise: 5,
        alter: (fix, s) => (s > 1200 && s < 1500 ? null : fix),
      }),
      driveLog("leaves the route", "demo stage", demo, {
        alter: (fix, s) => (s < 900 ? fix : { ...fix, point: travel(fix.point, 90, 400) }),
      }),
      driveLog("noisy, on a messy road", messyName, messy, { noise: 4 }),
      driveLog("no speed or heading, on a messy road", messyName, messy, { noise: 3, alter: silent }),
      driveLog("noisy, out and back", thereName, there, { noise: 4 }),
      driveLog("from the start line", startName, start),
      driveLog("GPS gone for 6 s at a time", messyName, messy, {
        noise: 3,
        alter: (fix) => (fix.time % 20 > 14 ? null : fix),
      }),
      driveLog("waits before a corner, and is told again", messyName, messy, { stop: { s: 450, seconds: 20 } }),
      driveLog("a stuck voice, from the start line", startName, start, { stuck: true }),
      driveLog("a little after the start", soonName, soon),
      driveLog("corners in pairs", pairsName, pairs),
      driveLog("behind a slow car", pairsName, pairs, { cap: () => 13 }),
      driveLog("in a queue that stops and goes", messyName, messy, {
        cap: (s, time) => (s > 360 ? Infinity : time % 12 < 7 ? 5 : 0),
      }),
      driveLog("GPS gone for 9 s at a time", messyName, messy, { alter: (fix) => (fix.time % 26 > 17 ? null : fix) }),
      driveLog("rejoins the route further back", messyName, messy, { detour: { from: 700, to: 850, back: 350 } }),
      // Alone, hiding a corner, in one, in one and hiding the next.
      driveLog("over crests", "demo stage", demo, { crests: [800, 1090, 1700, 2580, 3010, 3465] }),
      driveLog("with turns", town.name, town.points, { turns: town.legs }),
      driveLog("with turns and crests, noisy", town.name, town.points, { turns: town.legs, crests: [900, 1700, 2500], noise: 4 }),
      driveLog("with turns, in a queue", ring.name, ring.points, {
        turns: ring.legs,
        cap: (s, time) => (s < 380 || s > 520 ? Infinity : time % 12 < 7 ? 5 : 0),
      }),
      driveLog("a loop with turns", loop.name, loop.points, { turns: loop.legs }),
    ],
  };
}

if (process.argv[1]?.endsWith("vectors.js")) {
  writeFileSync("spec/vectors.json", `${JSON.stringify(vectors(), null, 1)}\n`);
}
