import assert from "node:assert/strict";
import { test } from "node:test";
import { Pace } from "../src/core/pace.js";
import { SimCar } from "../src/core/sim.js";
import { road } from "./road.js";

const corner = (entry, radius, exit = entry + 30) => ({ entry, apex: (entry + exit) / 2, exit, radius });

test("foresees when the car is at a corner, and when it starts slowing for it", () => {
  const [tight, open] = [corner(500, 12), corner(500, 250)];
  const [slow] = new Pace([tight]).ahead([tight], 200, 20);
  assert.ok(slow.entry > 300 / 20 && slow.entry < 18, `${slow.entry}`);
  assert.ok(slow.slowing > 10 && slow.slowing < 13, `${slow.slowing}`);
  const [easy] = new Pace([open]).ahead([open], 200, 20);
  assert.ok(Math.abs(easy.entry - 15) < 0.01 && easy.slowing === easy.entry);
  assert.deepEqual(new Pace([tight]).ahead([corner(5000, 12)], 200, 20), []);
});

test("a corner behind a crest is seen at the crest", () => {
  const hidden = { ...corner(500, 250), crest: 400 };
  const [place] = new Pace([hidden]).ahead([hidden], 200, 20);
  assert.ok(Math.abs(place.seen - 10) < 0.01 && Math.abs(place.entry - 15) < 0.01);
  const [over] = new Pace([hidden]).ahead([{ ...hidden, crest: 510 }], 200, 20);
  assert.equal(over.seen, over.entry);
});

test("knows which corner the car is slowing for", () => {
  const corners = [corner(500, 12), corner(600, 12)];
  const pace = new Pace(corners);
  assert.equal(pace.slowingFor(300, 20), null);
  assert.equal(pace.slowingFor(480, 11), corners[0]);
  assert.equal(pace.slowingFor(505, 6), null);
  assert.equal(pace.slowingFor(900, 20), null);
});

test("carries a car along the road as the demo car drives it", () => {
  const route = { path: road([[2000]]), corners: [corner(400, 12), corner(700, 40), corner(1100, 20)] };
  const pace = new Pace(route.corners);
  const car = new SimCar(route);
  const drive = Array.from({ length: 900 }, () => car.step(0.1));
  for (let i = 50; i < 800; i += 25) {
    for (const later of [0.3, 1, 6]) {
      const now = pace.after(later, drive[i].s, drive[i].speed);
      const then = drive[i + later * 10];
      assert.ok(Math.abs(now.s - then.s) < 1.5 * later, `${later} s from ${drive[i].s}: ${now.s}, not ${then.s}`);
      assert.ok(Math.abs(now.speed - then.speed) < 1.5, `${now.speed}, not ${then.speed}`);
    }
  }
});

test("a car that stands still is left where it is", () => {
  assert.deepEqual(new Pace([]).after(6, 300, 0), { s: 300, speed: 0 });
  assert.deepEqual(new Pace([]).after(0, 300, 12), { s: 300, speed: 12 });
});
