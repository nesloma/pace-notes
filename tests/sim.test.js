import assert from "node:assert/strict";
import { test } from "node:test";
import { findCorners } from "../src/core/corners.js";
import { demoPoints } from "../src/core/demo-stage.js";
import { distance, offset } from "../src/core/geo.js";
import { buildPath, pointAt } from "../src/core/path.js";
import { SimCar } from "../src/core/sim.js";

const path = buildPath(demoPoints());
const corner = (entry, exit, radius) => ({ entry, exit, radius });

function run(route, options, dt = 1) {
  const car = new SimCar(route, options);
  const rows = [];
  do rows.push(car.step(dt));
  while (!rows.at(-1).finished && rows.length < 20000);
  return rows;
}

test("brakes for corners, accelerates after them, and finishes", () => {
  const rows = run({ path, corners: [corner(1000, 1040, 15)] }, {}, 0.1);
  const speedAt = (s) => rows.find((row) => row.s >= s).speed;
  assert.ok(rows[0].speed < 1);
  assert.ok(Math.abs(speedAt(600) - 20) < 0.1);
  assert.ok(speedAt(970) < 17);
  assert.ok(speedAt(1000) < 7 && speedAt(1039) < 7);
  assert.ok(speedAt(1200) > 15);
  assert.ok(rows.at(-1).finished);
  assert.equal(rows.at(-1).s, path.length);
  for (let i = 1; i < rows.length - 1; i += 1) {
    const change = (rows[i].speed - rows[i - 1].speed) / 0.1;
    assert.ok(change < 2.1 && change > -3.2, `${change} m/s² at ${rows[i].s}`);
  }
});

test("a route without corners is driven at cruising speed", () => {
  const rows = run({ path, corners: [] });
  assert.equal(Math.max(...rows.map((row) => row.speed)), 20);
  assert.ok(rows.at(-1).finished);
});

test("fixes sit on the route, in simulated time", () => {
  const rows = run({ path, corners: [] });
  assert.equal(rows[4].fix.time, 5);
  assert.ok(distance(rows[4].fix.point, pointAt(path, rows[4].s).point) < 0.01);
});

test("noise is repeatable and about the size asked for", () => {
  const route = { path, corners: [] };
  const rows = run(route, { seed: 7, noise: 10 });
  assert.deepEqual(rows, run(route, { seed: 7, noise: 10 }));
  assert.notDeepEqual(rows, run(route, { seed: 8, noise: 10 }));
  const squares = rows.map((row) => distance(row.fix.point, pointAt(path, row.s).point) ** 2);
  const spread = Math.sqrt(squares.reduce((a, b) => a + b) / squares.length / 2);
  assert.ok(spread > 8 && spread < 12, `${spread}`);
});

test("the demo stage is about 4 km and never crosses itself", () => {
  assert.ok(path.length > 3500 && path.length < 4600, `${path.length}`);
  const flat = path.points.map((point) => offset(path.points[0], point));
  const side = (a, b, c) => Math.sign((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x));
  for (let i = 1; i < flat.length; i += 1) {
    for (let j = i + 2; j < flat.length; j += 1) {
      const [a, b, c, d] = [flat[i - 1], flat[i], flat[j - 1], flat[j]];
      const crosses = side(a, b, c) !== side(a, b, d) && side(c, d, a) !== side(c, d, b);
      assert.ok(!crosses, `${path.s[i]} crosses ${path.s[j]}`);
    }
  }
});

test("the demo stage shows off every kind of note", () => {
  const corners = findCorners(path);
  const some = (check) => assert.ok(corners.some(check), String(check));
  assert.ok(corners.length >= 14 && corners.length <= 24, `${corners.length} corners`);
  assert.ok(corners.filter((c) => c.shape === "hairpin").length >= 2);
  some((c) => c.shape === "square");
  some((c) => c.change?.kind === "tightens");
  some((c) => c.change?.kind === "opens");
  some((c) => c.long && c.tightGrade >= 5);
  some((c) => c.dir === "L");
  some((c) => c.dir === "R");
  some((c, i) => i > 0 && c.dir !== corners[i - 1].dir && c.entry - corners[i - 1].exit < 25);
  some((c, i) => i > 0 && c.entry - corners[i - 1].exit > 350);
  assert.ok(new Set(corners.map((c) => c.tightGrade)).size >= 5);
});
