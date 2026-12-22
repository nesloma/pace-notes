import assert from "node:assert/strict";
import { test } from "node:test";
import { demoPoints } from "../src/core/demo-stage.js";
import { travel } from "../src/core/geo.js";
import { buildPath, pointAt } from "../src/core/path.js";
import { randomNumbers } from "../src/core/sim.js";
import { Tracker } from "../src/core/tracker.js";

const HOME = [-121, 39];
const SEEDS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];

/** A path drawn from [metres, turn in degrees per 5 m] pieces. */
function draw(pieces, from = HOME, compass = 0) {
  const points = [from];
  for (const [metres, turn = 0] of pieces) {
    for (let i = 0; i < Math.round(metres / 5); i += 1) {
      compass += turn / 2;
      points.push(travel(points.at(-1), compass, 5));
      compass += turn / 2;
    }
  }
  return points;
}
const square = (side) => [
  [side], [50, 9], [side], [50, 9], [side], [50, 9], [side], [50, 9],
];

const fixAt = ({ point, heading }, time, speed, extra) => ({
  point, heading, speed, time, accuracy: 5, ...extra,
});

/** Positions once a second along a path; `to` before `from` drives it backwards. */
function cruise(path, { from = 0, to = path.length, speed = 15, time = 0 } = {}) {
  const dir = Math.sign(to - from);
  const fixes = [];
  for (let s = from; (to - s) * dir >= 0; s += dir * speed) {
    const at = pointAt(path, s);
    const heading = dir > 0 ? at.heading : (at.heading + 180) % 360;
    fixes.push({ ...fixAt({ point: at.point, heading }, time + fixes.length, speed), truth: s });
  }
  return fixes;
}

/** Runs noisy fixes through a tracker; each output row carries the true s. */
function track(path, fixes, { noise = 5, seed = 1, accuracy, silent = false } = {}) {
  const random = randomNumbers(seed);
  const error = () => (noise * (random() + random() + random() + random() - 2)) / Math.sqrt(1 / 3);
  const tracker = new Tracker(path);
  return fixes.map((fix) => {
    const point = travel(travel(fix.point, 0, error()), 90, error());
    const seen = { ...fix, point, accuracy: accuracy ?? Math.max(5, noise * 1.5) };
    if (silent) Object.assign(seen, { speed: null, heading: null });
    return { ...tracker.step(seen), truth: fix.truth, time: fix.time };
  });
}

const count = (rows, status) => rows.filter((row) => row.status === status).length;
const worst = (rows) =>
  Math.max(0, ...rows.filter((r) => r.status === "on").map((r) => Math.abs(r.s - r.truth)));

function check(name, rows, { error, on, settle = 0 }) {
  const settled = rows.slice(settle);
  const share = count(settled, "on") / settled.length;
  if (process.env.MEASURE) console.log(name, "worst", worst(rows).toFixed(1), "on", share.toFixed(2));
  assert.ok(worst(rows) <= error, `${name}: worst error ${worst(rows)}`);
  assert.ok(share >= on, `${name}: on only ${share}`);
}

const stage = buildPath(demoPoints());
const loop = buildPath(draw(square(600)));
const there = draw([[600], [60, 4], [600], [80, -3], [400]]);
const outAndBack = buildPath([...there, ...there.slice(0, -1).reverse()]);
// Legs about 16 m apart.
const switchbacks = buildPath(
  draw([[300], [25, 36], [200], [25, -36], [200], [25, 36], [200], [25, -36], [300]]),
);

test("a normal drive is followed closely", () => {
  for (const noise of [0, 3, 8, 15]) {
    for (const seed of SEEDS) {
      const rows = track(stage, cruise(stage), { noise, seed });
      check(`normal ${noise}m`, rows, { error: 8 + 2 * noise, on: 0.97, settle: 8 });
      assert.ok(rows.at(-1).s > stage.length - 40);
    }
  }
});

test("error that drifts slowly, as real GPS error does", () => {
  for (const path of [stage, switchbacks]) {
    for (const seed of SEEDS) {
      const random = randomNumbers(seed);
      let [east, north] = [0, 0];
      const fixes = cruise(path, { speed: 8 }).map((fix) => {
        east = 0.95 * east + 4 * (random() - 0.5);
        north = 0.95 * north + 4 * (random() - 0.5);
        return { ...fix, point: travel(travel(fix.point, 90, east), 0, north) };
      });
      const rows = track(path, fixes, { noise: 2, accuracy: 8, seed });
      check("drifting", rows, { error: 25, on: 0.95, settle: 10 });
    }
  }
});

test("the reported position never slips back a little", () => {
  const rows = track(stage, cruise(stage), { noise: 8 });
  for (let i = 1; i < rows.length; i += 1) {
    if (rows[i].status !== "on" || rows[i - 1].status !== "on") continue;
    const back = rows[i - 1].s - rows[i].s;
    assert.ok(back <= 0 || back >= 30, `slipped ${back}`);
  }
});

test("a loop is not finished at its start, and is at its end", () => {
  const waiting = Array.from({ length: 30 }, (_, time) => ({
    ...fixAt(pointAt(loop, 0), time, 0), truth: 0,
  }));
  for (const seed of SEEDS) {
    const rows = track(loop, [...waiting, ...cruise(loop, { time: 30 })], { noise: 8, seed });
    assert.equal(count(rows.slice(0, 30), "on"), 0);
    check("loop", rows, { error: 30, on: 0.97, settle: 38 });
    assert.ok(rows.at(-1).s > loop.length - 40);
  }
});

test("a loop joined a little before its start line starts at the start", () => {
  const fixes = [
    ...cruise(loop, { from: loop.length - 100 }).map((fix) => ({ ...fix, truth: 0 })),
    ...cruise(loop, { time: 7, to: 1000 }),
  ];
  for (const seed of SEEDS) {
    const rows = track(loop, fixes, { seed });
    assert.ok(rows.every((row) => row.status !== "on" || row.s < 1100));
    check("loop from behind", rows, { error: 30, on: 0.95, settle: 14 });
  }
});

test("out and back on the same road", () => {
  for (const silent of [false, true]) {
    for (const seed of SEEDS) {
      const rows = track(outAndBack, cruise(outAndBack), { noise: 6, seed, silent });
      check(`out and back${silent ? " silent" : ""}`, rows, { error: 45, on: 0.9, settle: 12 });
      assert.ok(rows.at(-1).s > outAndBack.length - 40);
    }
  }
});

test("out and back with the turn drawn as a single vertex", () => {
  const out = [HOME, travel(HOME, 0, 600), travel(HOME, 0, 1200)];
  const path = buildPath([...out, travel(HOME, 0.05, 600), HOME]);
  for (const seed of SEEDS) {
    const rows = track(path, cruise(path, { speed: 12 }), { noise: 5, seed });
    check("out and back, one vertex", rows, { error: 45, on: 0.93, settle: 12 });
    assert.ok(rows.at(-1).s > path.length - 40);
  }
});

test("switchback legs close together", () => {
  for (const noise of [3, 8, 12]) {
    for (const seed of SEEDS) {
      const rows = track(switchbacks, cruise(switchbacks, { speed: 8 }), { noise, seed });
      check(`switchbacks ${noise}m`, rows, { error: 15 + 2 * noise, on: 0.93, settle: 10 });
    }
  }
});

test("starting part of the way along", () => {
  for (const seed of SEEDS) {
    const rows = track(stage, cruise(stage, { from: 1700 }), { noise: 8, seed });
    check("mid-route", rows, { error: 28, on: 0.97, settle: 8 });
  }
});

test("two minutes stopped in traffic", () => {
  for (const at of [switchbacks.length / 2, 200]) {
    for (const silent of [false, true]) {
      for (const seed of SEEDS) {
        const first = cruise(switchbacks, { to: at, speed: 10 });
        const { truth, point, heading } = first.at(-1);
        const parked = Array.from({ length: 120 }, (_, i) => ({
          ...fixAt({ point, heading }, first.length + i, 0), truth,
        }));
        const after = cruise(switchbacks, { from: truth + 5, speed: 10, time: first.length + 120 });
        const rows = track(switchbacks, [...first, ...parked, ...after], { noise: 6, seed, silent });
        check(`traffic${silent ? " silent" : ""}`, rows, { error: 45, on: 0.9, settle: 12 });
      }
    }
  }
});

test("one wild fix is ignored", () => {
  for (const silent of [false, true]) {
    for (const compass of [0, 90, 180, 270]) {
      const fixes = cruise(stage);
      fixes[100].point = travel(fixes[100].point, compass, 200);
      const rows = track(stage, fixes, { silent });
      check(`spike${silent ? " silent" : ""}`, rows, { error: 45, on: 0.97, settle: 12 });
      assert.equal(count(rows.slice(95, 110), "on"), 15);
    }
  }
});

test("a 20 second tunnel", () => {
  for (const seed of SEEDS) {
    const fixes = cruise(stage).filter(({ time }) => time < 80 || time >= 100);
    const rows = track(stage, fixes, { noise: 8, seed });
    check("tunnel", rows, { error: 30, on: 0.97, settle: 8 });
  }
});

test("leaving the route and rejoining further on", () => {
  // The route bulges out one way while the car cuts the corner off.
  const path = buildPath(draw([[800], [50, 9], [400], [50, -9], [500], [50, -9], [400], [50, 9], [800]]));
  const leave = pointAt(path, 800);
  const rejoin = path.length - 800;
  const cut = [];
  for (let d = 15; d < 560; d += 15) cut.push(travel(leave.point, 0, d));
  for (const silent of [false, true]) {
    for (const seed of SEEDS) {
      const before = cruise(path, { to: 795 });
      const away = cut.map((point, i) => ({
        ...fixAt({ point, heading: 0 }, before.length + i, 15), truth: NaN,
      }));
      const after = cruise(path, { from: rejoin, time: before.length + away.length });
      const rows = track(path, [...before, ...away, ...after], { seed, silent });
      const gone = rows.slice(before.length + 9, before.length + 30);
      assert.equal(count(gone, "off"), gone.length);
      const early = rows.slice(before.length, before.length + away.length);
      for (const row of early) {
        if (row.status === "on") assert.ok(row.s < 900 || row.s > rejoin - 60, `claimed ${row.s}`);
      }
      const back = rows.slice(-after.length);
      check(`rejoin${silent ? " silent" : ""}`, back, { error: 40, on: 0.98, settle: 8 });
    }
  }
});

test("driving the route backwards", () => {
  for (const path of [stage, loop, switchbacks]) {
    for (const silent of [false, true]) {
      for (const seed of SEEDS) {
        const rows = track(path, cruise(path, { from: path.length, to: 0, speed: 12 }), { seed, silent });
        assert.equal(count(rows, "on"), 0);
        const share = count(rows.slice(12), "wrong-way") / (rows.length - 12);
        if (process.env.MEASURE) console.log("backwards", silent, share.toFixed(2));
        assert.ok(share > 0.9, `wrong-way only ${share}`);
      }
    }
  }
});

test("turning round part of the way along", () => {
  const out = cruise(stage, { to: 1500 });
  const rows = track(stage, [...out, ...cruise(stage, { from: 1490, to: 500, time: out.length })]);
  assert.equal(count(rows.slice(12, out.length), "on"), out.length - 12);
  assert.equal(count(rows.slice(out.length + 8), "wrong-way"), rows.length - out.length - 8);
});

test("a device that gives neither speed nor heading", () => {
  for (const noise of [3, 8]) {
    for (const seed of SEEDS) {
      const rows = track(stage, cruise(stage), { noise, seed, silent: true });
      check(`silent ${noise}m`, rows, { error: 15 + 3 * noise, on: 0.95, settle: 12 });
    }
  }
});

test("poor 40 m accuracy", () => {
  for (const seed of SEEDS) {
    const rows = track(stage, cruise(stage), { noise: 25, accuracy: 40, seed });
    check("40 m", rows, { error: 80, on: 0.8, settle: 20 });
  }
});

test("a car nowhere near the route is off it", () => {
  const point = travel(HOME, 270, 3000);
  const fixes = Array.from({ length: 10 }, (_, time) => fixAt({ point, heading: 0 }, time, 0));
  const rows = track(loop, fixes);
  assert.equal(rows[0].status, "locating");
  assert.equal(rows.at(-1).status, "off");
});

test("a parked car far from any ambiguity still waits for motion", () => {
  const fixes = Array.from({ length: 60 }, (_, time) => fixAt(pointAt(stage, 900), time, 0));
  assert.equal(count(track(stage, fixes, { noise: 6 }), "locating"), 60);
});

test("a 200 km route keeps up", () => {
  const path = buildPath(draw(Array.from({ length: 1000 }, (_, i) => [200, i % 2 ? 1 : -1])));
  assert.ok(path.points.length > 39000);
  const fixes = cruise(path, { from: 50000, to: 51500 });
  const start = performance.now();
  const rows = track(path, fixes);
  const each = (performance.now() - start) / fixes.length;
  if (process.env.MEASURE) console.log("ms per step", each.toFixed(1));
  assert.ok(each < 60, `${each} ms per step`); // generous: test machines are busy
  assert.equal(rows.at(-1).status, "on");
});
