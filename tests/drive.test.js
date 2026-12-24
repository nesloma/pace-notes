import test from "node:test";
import assert from "node:assert/strict";
import { findCorners } from "../src/core/corners.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { Drive } from "../src/core/drive.js";
import { travel } from "../src/core/geo.js";
import { speechSeconds } from "../src/core/notes.js";
import { buildPath, pointAt } from "../src/core/path.js";
import { applyReviews } from "../src/core/reviews.js";
import { SimCar } from "../src/core/sim.js";
import { arc, roadPoints } from "./road.js";

function demoRoute() {
  const path = buildPath(demoPoints());
  return { name: "Demo", kind: "demo", path, duration: null, corners: applyReviews(findCorners(path), []) };
}

/** Drives a whole route at 10 Hz with 1 Hz fixes. `alter` may change or drop a fix; a `stuck` voice is always busy. */
function run(route, { noise = 0, seed = 1, alter = (fix) => fix, stuck = false } = {}) {
  const car = new SimCar(route, { noise, seed });
  const drive = new Drive(route);
  const calls = [];
  const views = [];
  let speakingUntil = 0;
  for (let i = 0; i < 20_000; i += 1) {
    const time = i / 10;
    const truth = car.step(0.1);
    const fix = i % 10 === 0 ? alter({ ...truth.fix, time }, truth) : null;
    const view = drive.step({ time, fix, busy: stuck || time < speakingUntil });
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

test("a few seconds without GPS cost nothing", () => {
  const route = demoRoute();
  const { calls, views } = run(route, { alter: (fix) => (fix.time % 40 > 34 ? null : fix) });
  const spoken = calls.flatMap((call) => call.corners.map((corner) => corner.id));
  assert.deepEqual(spoken, route.corners.map((corner) => corner.id));
  for (const { status, s, truth } of views.slice(100)) {
    assert.notEqual(status, "weak-gps");
    if (status === "on") assert.ok(Math.abs(s - truth) < 16, `${s}, not ${truth}`);
  }
});

test("losing GPS for longer stops the notes rather than guessing, then they resume", () => {
  const route = demoRoute();
  const { views } = run(route, {
    alter: (fix, truth) => (truth.s > 1200 && truth.s < 1500 ? null : fix),
  });
  const lost = views.filter((view) => view.truth > 1340 && view.truth < 1490);
  assert.ok(lost.length > 0);
  assert.ok(lost.every((view) => view.status === "weak-gps" && !view.say && !view.next.length));
  assert.ok(views.some((view) => view.truth > 1700 && view.status === "on"));
});

test("a note heard just before GPS was lost is not said again when it is back", () => {
  const route = demoRoute();
  for (const lost of [7, 9]) {
    const { calls } = run(route, { alter: (fix) => (fix.time > 30 && fix.time % 40 > 40 - lost ? null : fix) });
    const spoken = calls.flatMap((call) => call.corners.map((corner) => corner.id));
    assert.equal(new Set(spoken).size, spoken.length, `${lost} s: ${spoken}`);
  }
});

test("after a while off the route, corners that lie ahead again are called again", () => {
  const route = demoRoute();
  const path = route.path;
  const drive = new Drive(route);
  const said = [];
  let time = 0;
  /** Drives from one place to another at 12 m/s, `aside` metres east of the road. */
  const go = (from, to, aside = 0) => {
    for (let s = from; s < to; s += 12, time += 1) {
      const { point, heading } = pointAt(path, s);
      const fix = { point: travel(point, 90, aside), accuracy: 5, speed: 12, heading, time };
      for (let tick = 0; tick < 10; tick += 1) {
        const view = drive.step({ time: time + tick / 10, fix: tick ? null : fix });
        if (view.say) said.push(...view.say.corners.map((corner) => corner.id));
      }
    }
  };
  go(0, 900);
  go(900, 1300, 400);
  const before = said.length;
  go(300, 900);
  const again = said.slice(before);
  const expected = route.corners.filter(({ entry }) => entry > 450 && entry < 900).map(({ id }) => id);
  assert.ok(expected.length > 1 && expected.every((id) => said.slice(0, before).includes(id)));
  assert.ok(expected.every((id) => again.includes(id)), `${again}, not ${expected}`);
});

test("a stuck voice does not silence the drive", () => {
  const route = demoRoute();
  const { calls } = run(route, { stuck: true });
  const spoken = new Set(calls.flatMap((call) => call.corners.map((corner) => corner.id)));
  assert.ok(spoken.size >= route.corners.length - 1, `${spoken.size} of ${route.corners.length}`);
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
  const { calls, last } = run(route, { noise: 4, alter: (fix) => ({ ...fix, speed: null, heading: null }) });
  const spoken = new Set(calls.flatMap((call) => call.corners.map((corner) => corner.id)));
  assert.ok(spoken.size >= route.corners.length - 2, `${spoken.size} of ${route.corners.length}`);
  assert.equal(last.stats.called, spoken.size);
});

test("a corner right at the start is said while the car still waits there", () => {
  const path = buildPath(roadPoints([[15], arc(20, 70), [300], arc(30, -60), [200]]));
  const route = { name: "Start", kind: "demo", path, duration: null, corners: applyReviews(findCorners(path), []) };
  const { calls, last } = run(route);
  assert.equal(calls[0].time, 0);
  assert.equal(calls[0].corners[0].id, "c1");
  assert.equal(last.stats.called, 2);
});

test("a crest is called in its place, and shown with the corner it comes before or is in", () => {
  const route = demoRoute();
  const i = route.corners.findIndex((corner, k) => corner.entry - (route.corners[k - 1]?.exit ?? 0) > 400);
  const { id, entry, exit } = route.corners[i];
  const crest = (s) => ({ id: `crest${s}`, kind: "crest", entry: s, exit: s });
  const shown = ({ views }, s) => views.find((view) => view.s >= s && view.next.length).next[0];

  const lone = run({ ...route, crests: [crest(entry - 250)] });
  assert.ok(lone.calls.some((call) => call.text === "crest" && !call.corners.length));
  const before = shown(lone, entry - 300);
  assert.equal(before.corner.id, id, "the corner keeps its place");
  assert.ok(before.crest > 40 && before.crest <= 50 && before.distance > 290);
  assert.equal(shown(lone, entry - 200).crest, null, "behind the car");
  assert.equal(lone.last.stats.called, route.corners.length, "a crest is not counted");

  const over = run({ ...route, crests: [crest((entry + exit) / 2)] });
  assert.ok(over.calls.some((call) => call.text.includes("over crest")));
  const inside = shown(over, entry - 100);
  assert.ok(inside.crest > inside.distance);
  assert.ok(run(route).views.every((view) => view.next.every((next) => next.crest === null)));
});
