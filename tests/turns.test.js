import assert from "node:assert/strict";
import { test } from "node:test";
import { Caller } from "../src/core/caller.js";
import { findCorners } from "../src/core/corners.js";
import { joinCrests } from "../src/core/crests.js";
import { Drive } from "../src/core/drive.js";
import { noteFor, phraseFor, speechSeconds } from "../src/core/notes.js";
import { buildPath } from "../src/core/path.js";
import { SimCar } from "../src/core/sim.js";
import { findTurns, joinTurns, readDirection } from "../src/core/turns.js";
import { arc, directed } from "./road.js";

const LEFT = arc(8, -90);
const RIGHT = arc(8, 90);

/** The route along a road with directions, or along `points` with those of `legs`. */
function routeOf(parts, { legs, points } = {}) {
  const road = parts && directed(parts);
  const path = buildPath(points ?? road.points);
  const corners = findCorners(path);
  return { path, corners, turns: findTurns(path, corners, legs ?? [road.steps]) };
}
const said = ({ turns }) => turns.map((turn) => noteFor(turn, "numeric"));

/** Drives the route as the simulated car does: every phrase with its time and place. */
function drive(route, { crests } = {}) {
  const run = new Drive({ ...route, crests });
  const car = new SimCar(route);
  const calls = [];
  let quietAt = 0;
  let view;
  for (let tick = 0; tick < 20_000; tick += 1) {
    const time = tick / 10;
    const { fix } = car.step(0.1);
    view = run.step({ time, fix: tick % 10 ? null : { ...fix, time }, busy: time < quietAt });
    if (view.say) {
      quietAt = time + speechSeconds(view.say.text);
      calls.push({ ...view.say, time, s: view.s, end: quietAt });
    }
    if (view.status === "finished") break;
  }
  assert.equal(view.status, "finished");
  return { calls, texts: calls.map((call) => call.text), stats: view.stats };
}

test("directions say which way to go, and onto what", () => {
  const read = (text) => {
    const { way, roundabout, road } = readDirection(text);
    return [way, roundabout, road];
  };
  assert.deepEqual(read("Turn left onto Oak St"), ["left", null, "Oak St"]);
  assert.deepEqual(read("Take a slight right turn onto Cañada Ln"), ["bear right", null, "Cañada Ln"]);
  assert.deepEqual(read("Take a sharp left turn"), ["sharp left", null, null]);
  assert.deepEqual(read("Keep right onto AR-23 toward Huntsville, Eureka Springs"), ["keep right", null, "AR-23"]);
  assert.deepEqual(read("Take exit 9 onto Alt US-74 E, US-74-A East toward Knoxville"), ["exit", null, "Alt US-74 E"]);
  assert.deepEqual(read("Take the exit on the left"), ["exit left", null, null]);
  assert.deepEqual(read("Continue onto S Main St"), ["straight", null, "S Main St"]);
  assert.deepEqual(read("Make a U-turn"), ["back", null, null]);
  assert.deepEqual(read("At the roundabout, take the third exit onto River Rd"), [null, 3, "River Rd"]);
  assert.deepEqual(read("At the roundabout, turn left onto Bolton Rd"), ["left", 0, "Bolton Rd"]);
  assert.equal(readDirection("Mind the sheep"), null);
});

test("a turn takes the place of the corner that is the junction", () => {
  const route = routeOf([[400], "Turn left onto Oak St", LEFT, [300], arc(40, 60), [300]]);
  const [turn, finish] = route.turns;
  const [corner, bend] = route.corners;
  assert.deepEqual(said(route), ["turn left", "finish"]);
  assert.deepEqual(turn.corners, [corner.id]);
  assert.deepEqual([turn.entry, turn.exit, turn.road], [corner.entry, corner.exit, "Oak St"]);
  assert.equal(finish.entry, route.path.length);
  const notes = joinTurns(joinCrests(route.corners, []), route.turns);
  assert.deepEqual(notes.map((note) => note.id), [turn.id, bend.id, finish.id]);
});

test("without directions there is nothing but the finish", () => {
  assert.deepEqual(said(routeOf([[400], LEFT, [300]], { legs: [] })), ["finish"]);
});

test("starting, parking and arriving are no turns, and a road that goes on is told only if the directions do", () => {
  const route = routeOf([[300], "Prepare to park your car near Oak St", [100], "Continue onto Elm St", [300]]);
  assert.deepEqual(said(route), ["straight on", "finish"]);
});

test("where the road forks, the fork comes first and then its corner", () => {
  const gentle = routeOf([[400], "Keep right onto Elm St", arc(300, 12), [400]]);
  assert.deepEqual(said(gentle), ["keep right", "finish"]);
  const tight = routeOf([[400], "Keep right onto Elm St", arc(40, 80), [400]]);
  const notes = joinTurns(tight.corners, tight.turns);
  assert.match(phraseFor(notes.slice(0, 2), "numeric"), /^keep right into right \d/);
});

test("a roundabout is one note, with the exit to take or the way to go", () => {
  const ring = (text) => routeOf([[400], arc(25, 40), arc(18, -100), text, arc(20, 50), [400]]);
  const second = ring("At the roundabout, take the second exit onto Elm St");
  assert.deepEqual(said(second), ["roundabout, second exit", "finish"]);
  assert.deepEqual(joinTurns(second.corners, second.turns).map((note) => note.kind), ["turn", "turn"]);
  assert.equal(noteFor(second.turns[0], "numeric", { brief: true }), "second exit");
  assert.deepEqual(said(ring("At the roundabout, continue onto Elm St")), ["roundabout, straight on", "finish"]);
});

test("two steps on one bend are one turn, onto the road it ends on", () => {
  const route = routeOf([[400], "Turn left onto Oak St", arc(12, -45), "Turn left onto Elm St", arc(12, -45), [300]]);
  assert.deepEqual(said(route), ["turn left", "finish"]);
  assert.equal(route.turns[0].road, "Elm St");
});

test("an exit is to a side only if the road shows it", () => {
  assert.deepEqual(said(routeOf([[400], "Take exit 9", arc(120, 20), [400]])), ["exit right", "finish"]);
  assert.deepEqual(said(routeOf([[400], "Take exit 9", [400]])), ["take the exit", "finish"]);
});

test("on a loop with its U-turns cut out, the road that is left says which way to turn", () => {
  // The first leg goes right at a junction to a dead end; the next comes back and goes straight over.
  const first = directed([[500], "Turn right onto Side Rd", RIGHT, [300]]);
  const next = directed([[300], [500]], { start: first.points.at(-1), heading: 270 });
  const kept = directed([[500], LEFT, [500]]);
  const legs = [first.steps, next.steps];
  assert.deepEqual(said(routeOf(null, { legs, points: kept.points })), ["turn left", "finish"]);
  // If the road left goes straight on instead, there is nothing to say.
  assert.deepEqual(said(routeOf([[1000]], { legs: [first.steps] })), ["finish"]);
});

test("a turn is told early if there is time, and again right before it", () => {
  const { texts, calls } = drive(routeOf([[1500], "Turn right onto Elm St", RIGHT, [600]]));
  assert.equal(texts.length, 3);
  assert.match(texts[0], /^in \d+, turn right$/);
  assert.deepEqual(texts.slice(1), ["turn right", "finish"]);
  assert.ok(calls[1].time - calls[0].end > 4, "the two are apart");
  assert.deepEqual(calls[0].corners, []);
});

test("early word never comes in the way of a corner", () => {
  const bends = [arc(30, 70), [40], arc(30, -70), [40], arc(30, 70), [40], arc(30, -70), [40]];
  const parts = [[600], ...bends, ...bends, "Turn right onto Elm St", RIGHT, [600]];
  const { calls, stats } = drive(routeOf(parts));
  assert.equal(stats.called, 8);
  assert.ok(calls.some((call) => /turn right/.test(call.text)));
  for (const [i, call] of calls.entries()) {
    if (/^in /.test(call.text) && calls[i + 1]) assert.ok(calls[i + 1].time - call.end >= 3, call.text);
  }
});

test("early word is only of the very next turn", () => {
  const near = [[70], "Turn left onto Oak St", LEFT, [150], "Turn right onto Elm St", RIGHT, [600]];
  const route = routeOf(near);
  const { calls } = drive(route);
  const early = calls.find(({ text }) => /^in .*turn right$/.test(text));
  assert.ok(!early || early.s >= route.turns[0].entry, `told at ${early?.s}`);
});

test("a finish is told once, and near turns are not told early", () => {
  const { texts } = drive(routeOf([[90], "Turn right onto Elm St", RIGHT, [70], "Turn left onto Oak St", LEFT, [300]]));
  assert.equal(texts.filter((text) => /finish/.test(text)).length, 1);
  assert.ok(!texts.some((text) => /^in \d\d?,/.test(text)), texts.join(" | "));
  assert.ok(texts.some((text) => /turn left/.test(text)));
});

test("only corners count as called, and only those not taken by a turn", () => {
  const { stats, texts } = drive(routeOf([[500], "Turn left onto Oak St", LEFT, [500], arc(40, 60), [500]]));
  assert.equal(stats.called, 1);
  assert.ok(texts.some((text) => /^right/.test(text)));
});

test("the car slows for a junction as for any corner, so its turn is told in time", () => {
  const route = routeOf([[900], "Turn left onto Oak St", LEFT, [500]]);
  const { calls } = drive(route);
  const call = calls.find(({ text }) => text === "turn left");
  const needed = new Caller(joinTurns(route.corners, route.turns), "numeric", { corners: route.corners });
  const [first] = needed.pace.ahead([route.turns[0]], call.s, 20);
  assert.ok(first.slowing < first.entry, "slowing is expected");
  assert.ok(call.s < route.turns[0].entry - 60, `told at ${call.s}`);
});

test("directions that do not fit the route are left out", () => {
  const elsewhere = directed([[500], "Turn right onto Far Rd", RIGHT, [300]], { start: [-100, 40] });
  assert.deepEqual(said(routeOf([[1000]], { legs: [elsewhere.steps] })), ["finish"]);
});
