import test from "node:test";
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { distance, heading, travel, turnBetween } from "../src/core/geo.js";
import { buildPath } from "../src/core/path.js";
import { findCorners } from "../src/core/corners.js";
import {
  curviness, loopWaypoints, pickRoute, rankLoops, retraced, trimSpurs,
} from "../src/core/planner.js";

const START = [-122.4, 45.2];

/** Points from [turn in degrees, metres] moves; turns happen at a vertex. */
function drive(moves, start = START) {
  const points = [start];
  let compass = 0;
  for (const [turn, metres] of moves) {
    compass += turn;
    points.push(travel(points.at(-1), compass, metres));
  }
  return points;
}
const arc = (angle, radius, steps = 12) =>
  Array.from({ length: steps }, () => [
    angle / steps,
    (Math.abs(angle) * Math.PI * radius) / 180 / steps,
  ]);
const repeat = (count, make) => Array.from({ length: count }, (_, i) => make(i)).flat();
const sideOf = (i) => (i % 2 ? -1 : 1);

const routeFrom = (points) => {
  const path = buildPath(points);
  return { path, corners: findCorners(path) };
};
const straight = (metres) => routeFrom(drive([[0, metres]]));
const mountain = (bends) =>
  routeFrom(drive(repeat(bends, (i) => [[0, 90], ...arc(sideOf(i) * 80, 45)])));
const cityGrid = (blocks) => routeFrom(drive(repeat(blocks, (i) => [[sideOf(i) * 90, 120]])));
const outAndBack = (points) => [...points, ...points.slice(0, -1).reverse()];
/** A closed loop with rounded sides; `wiggle` bends make it curvier. */
const ring = (radius, wiggle = 0) =>
  routeFrom(
    Array.from({ length: 721 }, (_, i) =>
      travel(START, i / 2, radius + wiggle * Math.sin((i / 720) * Math.PI * 2 * 30)),
    ),
  );

test("curviness: straight is 0, mountain beats a denser city grid, always within 0..100", () => {
  assert.equal(curviness(straight(5000)), 0);
  const hills = curviness(mountain(30));
  const city = curviness(cityGrid(60));
  assert.ok(hills > 60 && hills <= 100, `mountain ${hills}`);
  assert.ok(city < 30, `city ${city}`);
});

test("curviness: slight street corners are not bends, tight right-angle bends are", () => {
  const skewed = curviness(routeFrom(drive(repeat(40, (i) => [[sideOf(i) * 55, 80]]))));
  assert.ok(skewed < 30, `skewed streets ${skewed}`);
  const bends = curviness(routeFrom(drive(repeat(30, (i) => [...arc(sideOf(i) * 90, 22), [0, 100]]))));
  assert.ok(bends > 60, `bends ${bends}`);
});

test("curviness: switchbacks count, and the figure is per km", () => {
  const pass = routeFrom(drive(repeat(8, (i) => [[0, 200], ...arc(sideOf(i) * 180, 9)])));
  assert.ok(curviness(pass) > 60, `${curviness(pass)}`);
  assert.ok(Math.abs(curviness(mountain(20)) - curviness(mountain(60))) <= 2);
});

test("retraced: one-way roads are 0, an out-and-back is nearly all", () => {
  assert.equal(retraced(straight(3000).path), 0);
  assert.ok(retraced(ring(800).path) < 0.01); // only the seam where it closes
  assert.ok(retraced(buildPath(outAndBack(drive([[0, 700], [30, 800]])))) > 0.95);
});

test("retraced: a spur off a loop counts by its share, whatever the point spacing", () => {
  const loop = ring(500).path.points;
  const onRing = travel(START, 180, 500);
  const from = loop.findIndex((point) => distance(point, onRing) < 1);
  const out = drive([[180, 500]], onRing);
  const path = buildPath([...loop.slice(0, from + 1), ...outAndBack(out), ...loop.slice(from)]);
  const share = 1000 / path.length;
  assert.ok(Math.abs(retraced(path) - share) < 0.03, `${retraced(path)} vs ${share}`);
});

test("retraced: switchback legs 15 m apart and crossings are not retraced", () => {
  const legs = buildPath(drive(repeat(10, (i) => [[0, 250], ...arc(sideOf(i) * 180, 7.5)])));
  assert.ok(retraced(legs) < 0.02, `${retraced(legs)}`);
  const cross = buildPath(drive([[0, 600], [90, 200], [90, 300], [90, 500]]));
  assert.ok(retraced(cross) < 0.02, `${retraced(cross)}`);
});

test("retraced: a lap driven twice is retraced, across the antimeridian too", () => {
  const lap = ring(400).path.points;
  assert.ok(retraced(buildPath([...lap, ...lap.slice(1)])) > 0.95);
  const fiji = outAndBack(drive([[80, 1500]], [179.995, -17]));
  assert.ok(retraced(buildPath(fiji)) > 0.9);
});

test("retraced: 40,000 points are quick", () => {
  const path = buildPath(outAndBack(drive(repeat(20_000, (i) => [[sideOf(i) * 4, 8]]))));
  const began = performance.now();
  assert.ok(retraced(path) > 0.95);
  const took = performance.now() - began;
  assert.ok(took < 1500, `${took} ms`);
});

test("pickRoute: provider's best unless winding is wanted", () => {
  const routes = [straight(5000), mountain(33)];
  assert.ok(routes[1].path.length < 5000 * 1.35);
  assert.equal(pickRoute(routes, false), 0);
  assert.equal(pickRoute(routes, true), 1);
});

test("pickRoute: ignores long detours and routes that double back", () => {
  assert.equal(pickRoute([straight(5000), mountain(80)], true), 0);
  const doubled = routeFrom(outAndBack(mountain(17).path.points));
  assert.ok(doubled.path.length < 5000 * 1.35);
  assert.equal(pickRoute([straight(5000), doubled], true), 0);
});

test("loopWaypoints: start and waypoints share a circle lying towards the bearing", () => {
  for (const bearing of [0, 75, 200, 330]) {
    const length = 40_000;
    const radius = length / 1.3 / (2 * Math.PI);
    const waypoints = loopWaypoints(START, length, bearing);
    const centre = travel(START, bearing, radius);
    assert.equal(waypoints.length, 3);
    for (const point of [START, ...waypoints]) {
      assert.ok(Math.abs(distance(centre, point) - radius) < radius * 0.002);
    }
    assert.ok(Math.abs(turnBetween(bearing, heading(START, waypoints[1]))) < 0.5);
    // In order around the circle: neighbours are a quarter turn apart.
    const ringPoints = [START, ...waypoints, START];
    for (let i = 1; i < ringPoints.length; i += 1) {
      const chord = distance(ringPoints[i - 1], ringPoints[i]);
      assert.ok(Math.abs(chord - radius * Math.SQRT2) < radius * 0.01);
    }
  }
});

test("rankLoops: curvier first, then closer to the length; bad loops dropped", () => {
  const plain = ring(1000);
  const curvy = ring(1000, 25);
  const target = plain.path.length;
  const doubled = routeFrom(outAndBack(mountain(18).path.points));
  assert.ok(doubled.path.length > target * 0.5 && doubled.path.length < target * 1.8);
  const routes = [plain, ring(300), ring(1400), doubled, curvy, ring(2500)];
  assert.deepEqual(rankLoops(routes, target), [4, 0, 2]);
  assert.deepEqual(rankLoops([], target), []);
});

test("rankLoops: more than half as long again is not the loop asked for", () => {
  const loop = ring(1000, 25);
  assert.deepEqual(rankLoops([loop], loop.path.length / 1.6), []);
  assert.deepEqual(rankLoops([loop], loop.path.length / 0.5), []);
});

test("trimSpurs: removes there-and-back detours and nothing else", () => {
  const loop = ring(500).path.points;
  const spur = outAndBack(drive([[180, 300], [40, 200]], loop[200]));
  // A router may repeat the point where it turns round at a waypoint.
  const tip = spur.length >> 1;
  const doubled = [...spur.slice(0, tip + 1), ...spur.slice(tip)];
  const detour = [...loop.slice(0, 200), ...doubled, ...loop.slice(201)];
  assert.deepEqual(trimSpurs(detour), trimSpurs(loop));
  assert.equal(trimSpurs(loop).length, loop.length);
  assert.equal(trimSpurs(outAndBack(drive([[0, 700], [30, 800]]))).length, 1);
  // Leaving home and returning on the same road is part of the loop.
  const lane = drive([[0, 400]]);
  const block = drive([[90, 300], [-90, 300], [-90, 300], [-90, 300]], lane[1]);
  const lollipop = [...lane, ...block.slice(1), START];
  assert.equal(trimSpurs(lollipop).length, lollipop.length);
});

// --- The planning part of app.js, with a fake phone and fake Mapbox ----------

const app = { state: null, actions: null };
let locate = null; // stands in for getCurrentPosition
let answer = null; // (url) => body, or a [body, status] pair

test("planning: set up the app", async () => {
  registerHooks({
    resolve: (name, context, next) =>
      name === "./ui/ui.js"
        ? { url: "data:text/javascript,export const createUI = globalThis.fakeUI;", shortCircuit: true }
        : next(name, context),
  });
  const define = (name, value) =>
    Object.defineProperty(globalThis, name, { value, configurable: true, writable: true });
  define("fakeUI", (_, actions) => {
    app.actions = actions;
    return { render: (state) => (app.state = state), drive() {} };
  });
  define("document", { getElementById() {}, addEventListener() {}, removeEventListener() {} });
  define("localStorage", { getItem: (key) => (key.endsWith("Token") ? "pk.saved" : null), setItem() {} });
  define("navigator", {
    geolocation: {
      getCurrentPosition: (...args) => locate(...args),
      watchPosition: () => 1,
      clearWatch() {},
    },
  });
  define("fetch", async (url) => {
    const [body, status] = [await answer(new URL(url))].flat();
    return new Response(JSON.stringify(body), { status: status ?? 200 });
  });
  await import("../src/app.js");
  assert.equal(app.state.screen, "home");
});

const position = (accuracy = 10) => ({
  coords: { longitude: START[0], latitude: START[1], accuracy },
  timestamp: Date.now(),
});
const located = (accuracy) => (locate = (done) => done(position(accuracy)));
const place = (point) => ({
  features: [{ geometry: { coordinates: point }, properties: { name: "Somewhere" } }],
});
const directions = (...lines) => ({
  code: "Ok",
  routes: lines.map((coordinates) => ({ geometry: { coordinates }, distance: 1, duration: 600 })),
});
const isSearch = (url) => url.pathname.includes("searchbox");
const TARGET = travel(START, 0, 5000);

test("planning: a destination next door or across the continent asks for no route", async () => {
  located();
  for (const [metres, message] of [[20, /already at Somewhere/], [900_000, /too far/]]) {
    answer = (url) => (isSearch(url) ? place(travel(START, 90, metres)) : assert.fail("paid for a route"));
    await app.actions.findRoute("x");
    assert.match(app.state.error, message);
    assert.equal(app.state.busy, null);
  }
});

test("planning: a route that goes nowhere is dropped, or explained if it is the only one", async () => {
  located();
  const still = [START, START];
  answer = (url) => (isSearch(url) ? place(TARGET) : directions(still));
  await app.actions.findRoute("x");
  assert.match(app.state.error, /already at Somewhere/);
  answer = (url) => (isSearch(url) ? place(TARGET) : directions(still, drive([[0, 5000]])));
  await app.actions.findRoute("x");
  assert.equal(app.state.screen, "preview");
  assert.equal(app.state.plan.options.length, 1);
  app.actions.goHome();
});

test("planning: a rough position is refused", async () => {
  located(3000);
  answer = () => assert.fail("asked Mapbox");
  await app.actions.findLoop(30);
  assert.match(app.state.error, /precise location/);
});

const inTurn = (answers) => () => answers.shift();
const lap = ring((15 * 1609.344) / 2 / Math.PI).path.points;

test("planning: a loop survives bad answers in the other directions", async () => {
  located();
  const urls = [];
  const next = inTurn([[{ code: "NoSegment" }, 422], directions([START, START]), directions(lap), [{}, 500]]);
  answer = (url) => {
    urls.push(url);
    return next();
  };
  await app.actions.findLoop(15);
  assert.equal(app.state.error, null);
  assert.equal(app.state.plan.options.length, 1);
  assert.equal(urls.length, 4);
  for (const url of urls) assert.equal(url.searchParams.get("exclude"), "motorway,ferry");
  app.actions.goHome();
});

test("planning: with no loop, a fault is reported ahead of missing roads", async () => {
  located();
  const noRoad = [{ code: "NoSegment" }, 422];
  const outAndIn = directions([START, TARGET, START]);
  answer = inTurn([noRoad, noRoad, outAndIn, noRoad]);
  await app.actions.findLoop(15);
  assert.match(app.state.error, /No good loop/);
  answer = inTurn([noRoad, outAndIn, [{}, 401], noRoad]);
  await app.actions.findLoop(15);
  assert.match(app.state.error, /token/);
});

test("planning: late answers never replace what the driver did next", async () => {
  const held = [];
  answer = (url) => (isSearch(url) ? place(TARGET) : directions(drive([[0, 5000]])));
  locate = (done) => held.push(done);

  const cancelled = app.actions.findRoute("one");
  app.actions.cancel();
  held.pop()(position());
  await cancelled;
  assert.equal(app.state.screen, "home");

  const left = app.actions.findRoute("two");
  app.actions.goHome();
  assert.equal(app.state.busy, null);
  held.pop()(position());
  await left;
  assert.equal(app.state.screen, "home");

  const older = app.actions.findRoute("three");
  const newer = app.actions.findRoute("four");
  held.pop()(position());
  await newer;
  const { plan } = app.state;
  assert.ok(plan);
  held.pop()(position());
  await older;
  assert.equal(app.state.plan, plan);
  app.actions.goHome();

  const during = app.actions.findRoute("five");
  app.actions.startDemo();
  held.pop()(position());
  await during;
  assert.equal(app.state.screen, "drive");
  app.actions.stopDrive();
});
