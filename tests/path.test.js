import assert from "node:assert/strict";
import { test } from "node:test";
import { travel } from "../src/core/geo.js";
import { buildPath, placesNear } from "../src/core/path.js";

const HOME = [-121, 39];
const north = (metres, east = 0) => travel(travel(HOME, 0, metres), 90, east);

test("points on top of each other are one point", () => {
  const path = buildPath([north(0), north(0), north(100), north(101, 1), north(99.5), north(200)]);
  assert.equal(path.points.length, 3);
  assert.ok(path.headings.every((heading) => Math.min(heading, 360 - heading) < 2));
});

test("a join between legs that runs on and comes back is straightened", () => {
  for (const past of [3, 6, 14]) {
    const legs = {
      "back to the join": [north(100), north(100 + past), north(100)],
      "no vertex at the join": [north(100 + past), north(100)],
      "several points": [north(100), north(100 + past / 2), north(100 + past), north(100 + past / 2), north(100)],
      "a little to one side": [north(100), north(100 + past, 0.5), north(100, 0.5)],
    };
    for (const [name, middle] of Object.entries(legs)) {
      const path = buildPath([north(0), ...middle, north(300)]);
      assert.ok(Math.abs(path.length - 300) < 1, `${name}, ${past} m past: ${path.length}`);
    }
  }
});

test("a real out-and-back leg is kept", () => {
  assert.ok(Math.abs(buildPath([north(0), north(100), north(0)]).length - 200) < 1);
  const spur = buildPath([north(0), north(140), north(100), north(300)]);
  assert.ok(Math.abs(spur.length - 380) < 1);
});

test("both legs of a U-turn on the spot are near a point beside them", () => {
  const path = buildPath([north(0), north(300), north(0, 1)]);
  const places = placesNear(path, north(200, 4), 20).map((place) => Math.round(place.s));
  assert.deepEqual(places, [200, 400]);
});

test("a point beside a gentle bend is in one place", () => {
  const bend = [north(0), north(20), north(40, 1), north(60, 3), north(80, 6)];
  assert.equal(placesNear(buildPath(bend), north(41, 6), 20).length, 1);
});
