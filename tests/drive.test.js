import test from "node:test";
import assert from "node:assert/strict";
import { findCorners } from "../src/core/corners.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { Drive } from "../src/core/drive.js";
import { travel } from "../src/core/geo.js";
import { speechSeconds } from "../src/core/notes.js";
import { buildPath } from "../src/core/path.js";
import { applyReviews } from "../src/core/reviews.js";
import { SimCar } from "../src/core/sim.js";

function demoRoute() {
  const path = buildPath(demoPoints());
  return { name: "Demo", kind: "demo", path, duration: null, corners: applyReviews(findCorners(path), []) };
}

/** Drives a whole route at 10 Hz with 1 Hz fixes. `alter` may change or drop a fix. */
function run(route, { noise = 0, seed = 1, alter = (fix) => fix } = {}) {
  const car = new SimCar(route, { noise, seed });
  const drive = new Drive(route);
  const calls = [];
  const views = [];
  let speakingUntil = 0;
  for (let i = 0; i < 20_000; i += 1) {
    const time = i / 10;
    const truth = car.step(0.1);
    const fix = i % 10 === 0 ? alter({ ...truth.fix, time }, truth) : null;
    const view = drive.step({ time, fix, busy: time < speakingUntil });
    if (view.say) {
      const seconds = speechSeconds(view.say.text);
      speakingUntil = time + seconds;
      calls.push({ ...view.say, time, s: truth.s, speed: truth.speed, seconds });
    }
    views.push({ ...view, truth: truth.s });
    if (view.status === "finished" || truth.finished) break;
  }
  return { calls, views, last: views.at(-1) };
}

test("the demo stage: every corner is called once, in order, before the car reaches it", () => {
  const route = demoRoute();
  const { calls, last } = run(route);
  const spoken = calls.flatMap((call) => call.corners.map((corner) => corner.id));
  assert.deepEqual(spoken, route.corners.map((corner) => corner.id));
  for (const call of calls) {
    assert.ok(
      call.s + call.speed * call.seconds <= call.corners[0].entry + 5,
      `"${call.text}" finished too late`,
    );
  }
  assert.equal(last.status, "finished");
  assert.ok(last.stats.distance > route.path.length * 0.9);
});

test("ordinary GPS noise does not lose or repeat corners", () => {
  const route = demoRoute();
  for (const seed of [1, 2, 3, 4, 5]) {
    const { calls } = run(route, { noise: 6, seed });
    const spoken = calls.flatMap((call) => call.corners.map((corner) => corner.id));
    assert.equal(new Set(spoken).size, spoken.length, `repeat with seed ${seed}`);
    assert.ok(spoken.length >= route.corners.length - 1, `lost corners with seed ${seed}`);
  }
});

test("losing GPS stops the notes rather than guessing, then they resume", () => {
  const route = demoRoute();
  const { views } = run(route, {
    alter: (fix, truth) => (truth.s > 1200 && truth.s < 1500 ? null : fix),
  });
  const lost = views.filter((view) => view.truth > 1320 && view.truth < 1490);
  assert.ok(lost.length > 0);
  assert.ok(lost.every((view) => view.status === "weak-gps" && !view.say && !view.next.length));
  assert.ok(views.some((view) => view.truth > 1700 && view.status === "on"));
});

test("vague fixes are never used to place the car", () => {
  const { views } = run(demoRoute(), { alter: (fix) => ({ ...fix, accuracy: 120 }) });
  assert.ok(views.every((view) => view.status === "weak-gps" && !view.say));
});

test("driving away from the route goes quiet", () => {
  const route = demoRoute();
  const { views } = run(route, {
    alter: (fix, truth) =>
      truth.s < 800 ? fix : { ...fix, point: travel(fix.point, 90, 400) },
  });
  assert.ok(views.slice(-200).every((view) => view.status !== "on" && !view.say));
});

test("before the first fix there is no position and nothing to show", () => {
  const drive = new Drive(demoRoute());
  const view = drive.step({ time: 0 });
  assert.equal(view.status, "waiting");
  assert.equal(view.point, null);
  assert.deepEqual(view.next, []);
});

test("a phone that reports no speed or heading still gets its notes", () => {
  const route = demoRoute();
  const { calls } = run(route, { noise: 4, alter: (fix) => ({ ...fix, speed: null, heading: null }) });
  const spoken = calls.flatMap((call) => call.corners.map((corner) => corner.id));
  assert.equal(new Set(spoken).size, spoken.length);
  assert.ok(spoken.length >= route.corners.length - 2, `${spoken.length} of ${route.corners.length}`);
});
