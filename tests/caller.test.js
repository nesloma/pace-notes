import assert from "node:assert/strict";
import { test } from "node:test";
import { Caller } from "../src/core/caller.js";
import { GRADE_RADII, gradeForRadius } from "../src/core/corners.js";
import { speechSeconds } from "../src/core/notes.js";

const corner = (id, entry, extra = {}) => {
  const radius = extra.radius ?? 60;
  const grade = gradeForRadius(radius);
  return {
    id, dir: "L", grade, tightGrade: grade, shape: null, change: null, long: false, radius,
    entry, apex: entry + 10, exit: entry + 20, muted: false, remark: null, reviewed: false, ...extra,
  };
};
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

/** In order, once each, nothing lost, and every phrase over before its corner. */
function assertSound(corners, { caller, calls }, { missed = 0, slack = 0 } = {}) {
  const spoken = calls.flatMap((call) => call.corners.map((c) => c.id));
  const statuses = corners.filter((c) => !c.muted).map((c) => [c.id, caller.status(c.id)]);
  assert.deepEqual(spoken, statuses.filter(([, status]) => status === "called").map(([id]) => id));
  assert.equal(statuses.filter(([, status]) => status === "pending").length, 0);
  assert.ok(statuses.length - spoken.length <= missed, `missed ${statuses.length - spoken.length}`);
  for (const call of calls) {
    assert.ok(call.corners.length <= 3);
    assert.ok(call.endS <= call.corners[0].entry + slack, `"${call.text}" ended at ${call.endS}`);
  }
}

test("a lone corner after a long straight is called in time but not too soon", () => {
  const corners = [corner("a", 2000, { radius: 25 })];
  const result = drive(corners, 30);
  assertSound(corners, result);
  const [call] = result.calls;
  const secondsLeft = (2000 - call.endS) / 30;
  assert.ok(secondsLeft > 1.2 + 4 && secondsLeft < 7.5, `${secondsLeft}`); // reaction, then ~135 m braking
});

test("dense hairpins at 12 m/s are all called before they arrive", () => {
  for (const spacing of [32, 45, 70]) {
    const corners = hairpins(12, spacing);
    const result = drive(corners, 12);
    assertSound(corners, result);
    if (spacing < 40) assert.ok(result.calls.some((call) => call.corners.length > 1));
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
  for (const call of resumed.calls) assert.ok(call.corners[0].entry - call.s < 15);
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
  assert.equal(caller.step({ s: 96, speed: 20, time: 0, busy: false }).corners[0].id, "b");
  assert.equal(caller.status("a"), "missed");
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
  const { caller } = drive(corners, 15);
  caller.rewind(400);
  assert.deepEqual(["a", "b", "c"].map((id) => caller.status(id)), ["called", "pending", "pending"]);
  const again = drive(corners, 15, { caller, from: 400 });
  assert.deepEqual(again.calls.flatMap((call) => call.corners.map((c) => c.id)), ["b", "c"]);
});

test("random roads and speeds: once each, in order, before entry", () => {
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
