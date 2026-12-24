// Known inputs with the engine's exact answers. A port (iOS) passes when it
// gives the same answers. Run: npm run vectors, and review the diff.
import { writeFileSync } from "node:fs";
import { findCorners } from "../src/core/corners.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { Drive } from "../src/core/drive.js";
import { deg, travel } from "../src/core/geo.js";
import { joinLegs } from "../src/core/legs.js";
import { noteFor, WORDINGS } from "../src/core/notes.js";
import { buildPath } from "../src/core/path.js";
import { applyReviews, makeReview } from "../src/core/reviews.js";
import { SimCar } from "../src/core/sim.js";
import { arc, messyPoints, roadPoints } from "../tests/road.js";

const ROADS = {
  "hairpin after a two-point straight": [[300], arc(15, -178), [120]],
  "S-bend": [[150], arc(35, 70), arc(35, -70), [150]],
  "tightens then opens": [[150], arc(110, 45), arc(28, 60), [200], arc(28, -60), arc(110, -45), [150]],
  "gentle road, nothing to say": [[300], arc(900, 25), [300]],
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

/** A drive at 10 ticks a second. Each tick's `busy` lasts as long as the phrase text says. */
function driveLog(name, road, points, { noise = 0, alter = (fix) => fix } = {}) {
  const path = buildPath(points);
  const route = { name, kind: "demo", path, duration: null, corners: applyReviews(findCorners(path), []) };
  const car = new SimCar(route, { noise, seed: 7 });
  const drive = new Drive(route);
  const fixes = [];
  const calls = [];
  const statuses = [];
  for (let tick = 0; tick < 10_000; tick += 1) {
    const time = tick / 10;
    const truth = car.step(0.1);
    let fix = null;
    if (tick % 10 === 0) {
      const raw = alter({ ...truth.fix, time }, truth.s);
      if (raw) {
        fix = { ...raw, point: roundPoint(raw.point), speed: roundTo(raw.speed, 2), heading: roundTo(raw.heading, 1) };
        fixes.push(fix);
      }
    }
    const view = drive.step({ time, fix });
    if (view.say) calls.push({ time, s: Math.round(view.s), text: view.say.text });
    if (view.status !== statuses.at(-1)?.status) statuses.push({ time, status: view.status });
    if (view.status === "finished" || truth.finished) break;
  }
  return { name, road, fixes, calls, statuses };
}

export function vectors() {
  const demo = demoPoints().map(roundPoint);
  const faulty = Object.entries(FAULTY).map(([name, points]) => [name, points.map(roundPoint)]);
  const [[messyName, messy], , [thereName, there]] = faulty;
  const silent = (fix) => ({ ...fix, speed: null, heading: null });
  const bend = findCorners(buildPath(demo))[0];
  const review = makeReview(bend, { grade: 1, shape: null, remark: "gravel" });
  return {
    about:
      "10 ticks per second from time 0; each fix is delivered on the tick matching its time; busy is always false. A drive's road is the one of that name under corners.",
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
    ],
  };
}

if (process.argv[1]?.endsWith("vectors.js")) {
  writeFileSync("spec/vectors.json", `${JSON.stringify(vectors(), null, 1)}\n`);
}
