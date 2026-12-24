import assert from "node:assert/strict";
import { test } from "node:test";
import { Caller } from "../src/core/caller.js";
import { joinCrests } from "../src/core/crests.js";
import { GRADE_RADII, gradeForRadius } from "../src/core/corners.js";
import { speechSeconds } from "../src/core/notes.js";

const corner = (id, entry, extra = {}) => {
  const radius = extra.radius ?? 60;
  const grade = gradeForRadius(radius);
  return {
    id, dir: "L", grade, tightGrade: grade, shape: null, change: null, long: false, radius,
    entry, apex: entry + 10, exit: entry + 20, muted: false, remark: null, reviewed: false, crest: null, ...extra,
  };
};
const crest = (s) => ({ id: `crest${s}`, kind: "crest", entry: s, exit: s });
const hairpins = (count, spacing, from = 300) =>
  Array.from({ length: count }, (_, i) =>
    corner(`h${i}`, from + i * spacing, { dir: i % 2 ? "R" : "L", radius: 12, shape: "hairpin" }));

/** Drives at 10 Hz. `speed` is a number or f(s, time); `voice` scales real speech time. */
function drive(corners, speed, { caller = new Caller(corners, "numeric"), voice = 1, from = 0, seconds = 1200 } = {}) {
  const speedAt = typeof speed === "number" ? () => speed : speed;
  const end = (corners.at(-1)?.exit ?? 0) + 50;
  const calls = [];
  let s = from;
  let quietAt = -1;
  for (let tick = 0; tick < seconds * 10 && s < end; tick += 1) {
    const time = tick / 10;
    const v = speedAt(s, time);
    if (tick % 10 === 0) caller.pace.learn({ s, speed: v, time });
    const say = caller.step({ s, speed: v, time, busy: time < quietAt });
    if (say) {
      assert.ok(time >= quietAt, "talked over itself");
      quietAt = time + speechSeconds(say.text) * voice;
      calls.push({ ...say, s, time, v, endTime: quietAt, endS: null });
    }
    s += v / 10;
    const last = calls.at(-1);
    if (last && last.endS === null && time + 0.1 >= last.endTime) last.endS = s;
  }
  return { caller, calls, s };
}

/**
 * In order, nothing lost, and every phrase over before its corner. A corner may
 * be called again, but only right before it and not just after the last time.
 */
function assertSound(corners, { caller, calls }, { missed = 0, slack = 0 } = {}) {
  const ended = new Map();
  for (const call of calls) {
    call.corners.forEach((c, i) => {
      if (!ended.has(c.id)) return;
      assert.ok(call.time - ended.get(c.id) > 3, `${c.id} again after ${call.time - ended.get(c.id)} s`);
      assert.equal(i, 0);
    });
    for (const c of call.corners) ended.set(c.id, call.endTime);
  }
  const spoken = [...ended.keys()];
  const statuses = corners.filter((c) => !c.muted).map((c) => [c.id, caller.status(c.id)]);
  assert.deepEqual(spoken, statuses.filter(([, status]) => status === "called").map(([id]) => id));
  assert.equal(statuses.filter(([, status]) => status === "pending").length, 0);
  assert.ok(statuses.length - spoken.length <= missed, `missed ${statuses.length - spoken.length}`);
  for (const call of calls.filter((call) => call.corners.length)) {
    assert.ok(call.corners.length <= 3);
    assert.ok(call.endS <= call.corners[0].entry + slack, `"${call.text}" ended at ${call.endS}`);
  }
}

/** Speed that fits the road: `cruise`, less in a corner, speeding up and slowing down in between. */
const fitting = (corners, cruise, sideways = 3) => (s) => {
  const limits = corners.map(({ entry, exit, radius }) => {
    const slowest = Math.sqrt(sideways * radius);
    const away = s < entry ? 2 * 2.5 * (entry - s) : s > exit ? 2 * 2 * (s - exit) : 0;
    return Math.sqrt(slowest * slowest + away);
  });
  return Math.min(cruise, ...limits);
};

test("a lone corner after a long straight is called in time but not too soon", () => {
  const corners = [corner("a", 2000, { radius: 25 })];
  const result = drive(corners, 30);
  assertSound(corners, result);
  const [call] = result.calls;
  const secondsLeft = (2000 - call.endS) / 30;
  assert.ok(secondsLeft > 1.2 + 4 && secondsLeft < 7.5, `${secondsLeft}`); // reaction, then ~135 m braking
});

test("dense hairpins are all called before they arrive", () => {
  for (const spacing of [24, 32, 45, 70]) {
    const corners = hairpins(12, spacing);
    for (const sideways of [3, 5.5]) assertSound(corners, drive(corners, fitting(corners, 20, sideways)));
  }
});

test("every grade, speed and spacing is sound", () => {
  for (const radius of GRADE_RADII) {
    for (const speed of [3, 8, 15, 22, 30]) {
      for (const spacing of [90, 150, 400]) {
        const corners = Array.from({ length: 8 }, (_, i) => corner(`c${i}`, 600 + i * spacing, { radius }));
        assertSound(corners, drive(corners, speed));
      }
    }
  }
});

test("changing speed loses nothing", () => {
  const corners = [...hairpins(6, 45), ...Array.from({ length: 8 }, (_, i) => corner(`c${i}`, 700 + i * 90))];
  assertSound(corners, drive(corners, (s, t) => 11 + 7 * Math.sin(t / 3)), { slack: 2 });
  assertSound(corners, drive(corners, (s, t) => 11 + 2 * Math.sin(t * 20))); // noisy speed
});

test("an urgent corner behind a gentle one is chained and called for its own sake", () => {
  const corners = [corner("gentle", 1000, { radius: 250 }), corner("tight", 1060, { radius: 12 })];
  const result = drive(corners, 28);
  assert.equal(result.calls.length, 1);
  assert.equal(result.calls[0].text, "left 6 and left 1");
  assert.ok(1060 - result.calls[0].endS > 1.2 * 28 + (28 * 28 - 42) / 6 - 3);
});

test("a fourth corner is ready in time even though a phrase holds three", () => {
  const corners = [0, 40, 80].map((d, i) => corner(`g${i}`, 1000 + d, { radius: 200 }));
  corners.push(corner("urgent", 1130, { radius: 12 }));
  const result = drive(corners, 25);
  assertSound(corners, result);
  const call = result.calls.find((c) => c.corners.some((x) => x.id === "urgent"));
  assert.notEqual(call, result.calls[0]);
  assert.ok(1130 - call.endS > 1.2 * 25 + (25 * 25 - 42) / 6 - 3);
});

test("corners far apart are separate calls", () => {
  const corners = [corner("a", 500), corner("b", 900)];
  assert.equal(drive(corners, 15).calls.length, 2);
});

test("traffic: silent when stopped, and only close corners when crawling", () => {
  const corners = [corner("a", 300), corner("b", 400)];
  const stopped = drive(corners, 0, { from: 290, seconds: 600 });
  assert.equal(stopped.calls.length, 0);
  assert.equal(stopped.caller.status("a"), "pending");
  const resumed = drive(corners, 2.5, { from: 280 });
  assertSound(corners, resumed);
  for (const call of resumed.calls) assert.ok(call.corners[0].entry - call.s < 22);
  const stopGo = drive(corners, (s, t) => (t % 20 < 10 ? 0 : 6));
  assertSound(corners, stopGo);
});

test("creeping past a corner below talking speed marks it missed", () => {
  const corners = [corner("a", 50)];
  const { caller, calls } = drive(corners, 1);
  assert.equal(calls.length, 0);
  assert.equal(caller.status("a"), "missed");
});

test("falls back to brief, then to missed, as time runs out", () => {
  const c = corner("a", 100, { radius: 45, grade: 5, change: { kind: "tightens", grade: 3 }, long: true });
  const at = (s) => {
    const caller = new Caller([c], "numeric");
    return [caller.step({ s, speed: 20, time: 0, busy: false })?.text ?? null, caller.status("a")];
  };
  assert.deepEqual(at(60), ["left 3", "called"]);
  assert.deepEqual(at(20), ["left 5 tightens 3 long", "called"]);
  assert.deepEqual(at(95), [null, "missed"]);
  assert.deepEqual(at(105), [null, "missed"]);
});

test("a hopeless corner does not block the next", () => {
  const corners = [corner("a", 100), corner("b", 160)];
  const caller = new Caller(corners, "numeric");
  // The car will slow for the first corner, so there is still time before the second.
  assert.equal(caller.step({ s: 96, speed: 20, time: 0, busy: false }), null);
  assert.equal(caller.status("a"), "missed");
  assert.equal(caller.step({ s: 121, speed: 14, time: 1.5, busy: false }).corners[0].id, "b");
});

test("wrong speech estimates never cause duplicates, overlap or lost corners", () => {
  const corners = [...hairpins(9, 40), ...Array.from({ length: 6 }, (_, i) => corner(`c${i}`, 800 + i * 70))];
  assertSound(corners, drive(corners, 12, { voice: 0.6 }));
  assertSound(corners, drive(corners, 12, { voice: 1.3 }), { missed: 0, slack: 12 });
  const slow = drive(corners, 12, { voice: 3 });
  assertSound(corners, slow, { missed: 15, slack: 200 });
});

test("busy defers and a long remark starts earlier", () => {
  const c = corner("a", 300);
  const caller = new Caller([c], "numeric");
  assert.equal(caller.step({ s: 275, speed: 15, time: 0, busy: true }), null);
  assert.equal(caller.status("a"), "pending");
  assert.ok(caller.step({ s: 276, speed: 15, time: 0.1, busy: false }));
  const wordy = corner("a", 300, { remark: "narrow bridge just after the old red barn" });
  assert.ok(drive([wordy], 15).calls[0].s < drive([c], 15).calls[0].s - 20);
});

test("does not speak again before a voice can report busy", () => {
  const caller = new Caller(hairpins(6, 30, 100), "numeric");
  const input = { s: 60, speed: 12, busy: false };
  assert.ok(caller.step({ ...input, time: 5 }));
  assert.equal(caller.step({ ...input, time: 5.1 }), null);
});

test("muted corners are skipped", () => {
  const corners = [corner("a", 300), corner("b", 340, { muted: true }), corner("c", 380)];
  const result = drive(corners, 15);
  assertSound(corners, result);
  assert.equal(result.caller.status("b"), "pending");
});

test("rewind makes only later corners callable again", () => {
  const corners = [corner("a", 300), corner("b", 600), corner("c", 900)];
  const { caller, calls } = drive(corners, 15);
  caller.rewind(400, calls.at(-1).endTime + 9);
  assert.equal(caller.status("c"), "called", "only just heard");
  caller.rewind(400, 100);
  assert.deepEqual(["a", "b", "c"].map((id) => caller.status(id)), ["called", "pending", "pending"]);
  const again = drive(corners, 15, { caller, from: 400 });
  assert.deepEqual(again.calls.flatMap((call) => call.corners.map((c) => c.id)), ["b", "c"]);
});

test("random roads and speeds: all of them, in order, before entry", () => {
  let seed = 7;
  const random = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  for (let run = 0; run < 60; run += 1) {
    const corners = [];
    let s = 250;
    for (let i = 0; i < 25; i += 1) {
      const radius = 10 + random() * 240;
      const length = 20 + random() * 70;
      corners.push(corner(`c${i}`, s, { radius, dir: random() < 0.5 ? "L" : "R", exit: s + length }));
      s += length + random() * random() * 300;
    }
    const base = 5 + random() * 17;
    const swing = random() * base * 0.3;
    assertSound(corners, drive(corners, (_, t) => base + swing * Math.sin(t / 8)), { missed: 1, slack: 1 });
  }
});

test("a car still slow from the last corner is told of the next before it must slow again", () => {
  const corners = [corner("a", 300, { radius: 12 }), corner("b", 480, { radius: 12 })];
  const { calls } = drive(corners, fitting(corners, 20));
  const [, second] = calls;
  assert.equal(second.corners[0].id, "b");
  assert.ok(second.s > 300, "not before the corner in front has begun");
  assert.ok(second.endS < 480 - 60, "over before slowing starts"); // from 18 m/s it takes about 60 m
});

test("a corner far down the road is left out of the phrase, however long the one before it", () => {
  const long = corner("a", 300, { radius: 25, exit: 420, long: true });
  const corners = [long, corner("b", 430, { radius: 25 })];
  const { calls } = drive(corners, fitting(corners, 20));
  assert.deepEqual(calls.map((call) => call.corners.length), [1, 1]);
  assert.ok(calls[1].s > 300 && calls[1].endS < 430);
});

test("a corner that would be named as the car turns into the one in front shares its phrase", () => {
  const texts = (gap, exit) => {
    const corners = [corner("a", 300, { radius: 25, exit }), corner("b", exit + gap, { radius: 25, dir: "R" })];
    return drive(corners, fitting(corners, 20)).calls.map((call) => call.text);
  };
  assert.deepEqual(texts(5, 315), ["left 2 into right 2"]);
  assert.deepEqual(texts(5, 345), ["left 2", "right 2"], "time enough once the car is in the first");
  assert.deepEqual(texts(25, 315), ["left 2", "right 2"], "the road between them tells them apart");
});

test("a note heard before a long wait is said again", () => {
  const corners = [corner("a", 400, { radius: 12 })];
  // Stops for a minute, between the call and the corner.
  const { calls, caller } = drive(corners, (s, t) => (s > 290 && t < 90 ? 0 : fitting(corners, 20)(s)));
  assert.deepEqual(calls.map((call) => call.text), ["left 1", "left 1"]);
  assert.ok(calls[1].time >= 90);
  assert.equal(caller.called, 1);
});

test("in a queue that stops and goes, one corner is not said over and over", () => {
  const corners = [corner("a", 400, { radius: 12 })];
  const { calls } = drive(corners, (s, t) => (s < 300 ? 20 : t % 15 < 5 ? 4 : 0));
  assert.ok(calls.length > 1 && calls.length <= 3, `${calls.length} times`);
});

test("a keen driver and a gentle one are both learned from", () => {
  const corners = Array.from({ length: 12 }, (_, i) => corner(`c${i}`, 400 + i * 260, { radius: 20 }));
  for (const [cruise, sideways] of [[13, 1.8], [28, 4.5]]) {
    const result = drive(corners, fitting(corners, cruise, sideways));
    assertSound(corners, result);
    assert.ok(Math.abs(result.caller.pace.sideways - sideways) < 0.4, `${result.caller.pace.sideways}`);
  }
});

test("corners right at the start are said before setting off", () => {
  const corners = [corner("a", 10), corner("b", 100, { dir: "R" }), corner("c", 200)];
  const caller = new Caller(corners, "numeric");
  assert.equal(caller.open({ time: 0, busy: false }).text, "left 4, 70, right 4");
  assert.equal(caller.open({ time: 1, busy: false }), null);
  assert.equal(new Caller([corner("a", 200)], "numeric").open({ time: 0, busy: false }), null);
});

test("known voice lengths are used: a slower voice starts sooner", () => {
  const corners = [corner("a", 600, { radius: 25 })];
  const slow = new Caller(corners, "numeric", { seconds: (text) => 2 * speechSeconds(text) });
  assert.ok(drive(corners, 20, { caller: slow, voice: 2 }).calls[0].s < drive(corners, 20).calls[0].s - 10);
});

test("crests are called with the corners around them, in road order", () => {
  const corners = [corner("a", 600), corner("b", 1200)];
  const all = joinCrests(corners, [crest(900), crest(1165)]);
  const result = drive(all, 20);
  assertSound(corners, result);
  assert.deepEqual(result.calls.map((call) => call.text), ["left 4", "crest", "crest and left 4"]);
  assert.deepEqual(result.calls[1].corners, []);
  assert.equal(result.caller.called, 2, "crests are not counted as corners");
});

test("a corner hidden by a crest is told before the crest, however gentle or tight the one in front", () => {
  for (const radius of [12, 60, 250]) {
    for (const [first, brow] of [[12, 304], [12, 330], [60, 310], [60, 345]]) {
      const corners = [corner("a", 300, { radius: first }), corner("b", 370, { radius })];
      const { calls } = drive(joinCrests(corners, [crest(brow)]), fitting(corners, 20));
      const call = calls.find((c) => c.corners.some(({ id }) => id === "b"));
      assert.ok(call.endS < brow, `"${call.text}" over at ${call.endS}, crest at ${brow}`);
    }
  }
});

test("so is every other corner that the crest hides", () => {
  const corners = [corner("a", 341), corner("b", 371, { radius: 12, exit: 385 }), corner("c", 415, { dir: "R" })];
  for (const cruise of [10, 14, 20]) {
    const { calls } = drive(joinCrests(corners, [crest(300)]), fitting(corners, cruise));
    assert.deepEqual(calls.flatMap((call) => call.corners.map(({ id }) => id)), ["a", "b", "c"]);
    for (const call of calls) assert.ok(call.endS < 300, `"${call.text}" over at ${call.endS}`);
  }
});

test("with no time left for a crest, the corner behind it is still told", () => {
  const all = joinCrests([corner("a", 330, { radius: 25 })], [crest(300)]);
  const call = new Caller(all, "numeric").step({ s: 285, speed: 20, time: 0, busy: false });
  assert.equal(call.text, "left 2");
});

test("while the car slows for one corner no other tight one is named, unless they run together", () => {
  const said = (gap, s) => {
    const corners = [corner("a", 300), corner("b", 320 + gap, { radius: 34, dir: "R" })];
    const caller = new Caller(corners, "numeric");
    caller.call([corners[0]], "left 4", 0);
    return caller.step({ s, speed: 16, time: 5, busy: false })?.text ?? null;
  };
  assert.equal(said(15, 295), "right 3");
  assert.equal(said(25, 295), null);
  assert.equal(said(25, 301), "right 3");
});

test("a voice that stays busy far longer than its phrase is not waited for", () => {
  const corners = [corner("a", 300), corner("b", 600), corner("c", 900)];
  const caller = new Caller(corners, "numeric");
  const calls = [];
  for (let s = 0; s < 950; s += 2) {
    const say = caller.step({ s, speed: 20, time: s / 20, busy: true });
    if (say) calls.push({ ...say, s });
  }
  assert.deepEqual(calls.map((call) => call.corners[0].id), ["a", "b", "c"]);
  for (const call of calls) assert.ok(call.s < call.corners[0].entry - 40, `${call.s}`);
  // One that may still be talking is not cut off.
  const other = new Caller([corner("a", 100), corner("b", 150)], "numeric");
  assert.equal(other.step({ s: 60, speed: 12, time: 0, busy: false }).text, "left 4");
  assert.equal(other.step({ s: 105, speed: 12, time: 3, busy: true }), null);
  assert.equal(other.step({ s: 110, speed: 12, time: 3.5, busy: true }).text, "left 4");
});

test("a corner thought to be behind the car is called after all if it is not", () => {
  const corners = [corner("a", 300), corner("b", 700)];
  const caller = new Caller(corners, "numeric");
  assert.equal(caller.step({ s: 305, speed: 15, time: 0, busy: false }), null);
  assert.equal(caller.status("a"), "missed");
  assert.equal(caller.step({ s: 260, speed: 15, time: 1, busy: false }).text, "left 4");
});
