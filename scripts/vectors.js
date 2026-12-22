// Known inputs with the engine's exact answers. A port (iOS) passes when it
// gives the same answers. Run: npm run vectors, and review the diff.
import { writeFileSync } from "node:fs";
import { findCorners } from "../src/core/corners.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { Drive } from "../src/core/drive.js";
import { travel } from "../src/core/geo.js";
import { noteFor, WORDINGS } from "../src/core/notes.js";
import { buildPath } from "../src/core/path.js";
import { applyReviews, makeReview } from "../src/core/reviews.js";
import { SimCar } from "../src/core/sim.js";
import { arc, roadPoints } from "../tests/road.js";

const ROADS = {
  "hairpin after a two-point straight": [[300], arc(15, -178), [120]],
  "S-bend": [[150], arc(35, 70), arc(35, -70), [150]],
  "tightens then opens": [[150], arc(110, 45), arc(28, 60), [200], arc(28, -60), arc(110, -45), [150]],
  "gentle road, nothing to say": [[300], arc(900, 25), [300]],
};

const roundTo = (value, places) => Number(value.toFixed(places));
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
function driveLog(name, points, { noise = 0, alter = (fix) => fix } = {}) {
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
  return { name, fixes, calls, statuses };
}

export function vectors() {
  const demo = demoPoints().map(roundPoint);
  const bend = findCorners(buildPath(demo))[0];
  const review = makeReview(bend, { grade: 1, shape: null, remark: "gravel" });
  return {
    about: "10 ticks per second from time 0; each fix is delivered on the tick matching its time; busy is always false.",
    corners: [
      ...Object.entries(ROADS).map(([name, segments]) => {
        const points = roadPoints(segments).map(roundPoint);
        return { name, points, corners: describe(points) };
      }),
      { name: "demo stage", points: demo, corners: describe(demo) },
    ],
    review: {
      road: "demo stage",
      review,
      note: noteFor(applyReviews(findCorners(buildPath(demo)), [review])[0], "numeric"),
    },
    drives: [
      driveLog("clean", demo),
      driveLog("noisy, with a tunnel", demo, {
        noise: 5,
        alter: (fix, s) => (s > 1200 && s < 1500 ? null : fix),
      }),
      driveLog("leaves the route", demo, {
        alter: (fix, s) => (s < 900 ? fix : { ...fix, point: travel(fix.point, 90, 400) }),
      }),
    ],
  };
}

if (process.argv[1]?.endsWith("vectors.js")) {
  writeFileSync("spec/vectors.json", `${JSON.stringify(vectors(), null, 1)}\n`);
}
