import { clamp } from "./geo.js";

// Predicts how the car will move along the road ahead. It exists only to time
// speech, to carry the car over a gap in GPS and to drive the demo: nothing
// derived from it may be shown or spoken as a speed.

export const GRID = 5; // metres
const FAR = 1000; // metres; no note is started this early
export const SPEEDING_UP = 2; // m/s2
const HOLDING = 0.5; // m/s2, for a car that has kept one speed for...
const STEADY = 3; // ...seconds: at its cruising speed, or behind other traffic
const SLOWING = 0.8; // comfortable braking, as a share of comfortable cornering
const HARDEST = 5; // m/s2, how quickly a car faster than predicted can slow
const CREEP = 3; // m/s, the slowest any corner is taken
const STILL = 1; // m/s; below this GPS cannot tell whether a car moves

// What is assumed of a driver before any driving has been seen, and the limits
// of what may be learned.
const CRUISE = 20; // m/s
const SIDEWAYS = 3; // m/s2
const SIDEWAYS_RANGE = [1.5, 6];
const TELLING = 50; // metres; wider bends than this may not be what holds the car back
const CLEAR = 150; // metres without a corner in which a car goes as fast as it likes

export class Pace {
  /** `corners` includes muted ones: they are not called, but they still slow the car. */
  constructor(corners) {
    this.corners = corners;
    this.cruise = CRUISE;
    this.sideways = SIDEWAYS;
    this.steady = 0; // seconds at one speed, out of corners
    this.last = null; // the previous sample learned from
  }

  /** Watches how this driver takes bends and straights, about once a second. */
  learn({ s, speed, time }) {
    const last = this.last;
    if (last && time - last.time < 0.9) return;
    this.last = { s, speed, time };
    if (!last || s <= last.s) return;

    const near = this.corners.filter((corner) => corner.exit > last.s && corner.entry < s + CLEAR);
    const isSteady = Math.abs(speed - last.speed) < 0.3 && !near.some((corner) => corner.entry < s);
    this.steady = isSteady ? this.steady + time - last.time : 0;
    if (isSteady && !near.length) this.cruise += (speed - this.cruise) * 0.1;
    this.cruise = Math.max(this.cruise, speed);
    for (const { apex, radius } of near) {
      if (apex <= last.s || apex > s || radius > TELLING || speed < CREEP) continue;
      const felt = clamp((speed * speed) / radius, ...SIDEWAYS_RANGE);
      this.sideways += (felt - this.sideways) * 0.25;
    }
  }

  /**
   * For each of `notes` within reach, the seconds from now until the car is at
   * its entry; until it can be seen, which is the crest that hides it if there
   * is one; and until the car starts slowing down for it, or is there if it
   * need not. 0 is now, or already.
   */
  ahead(notes, s, speed) {
    const within = notes.filter((note) => note.entry - s < FAR);
    if (!within.length) return [];
    const speeds = this.speeds(s, speed, within.at(-1).entry);
    const seconds = secondsAlong(speeds);
    const secondsTo = (place) => {
      const at = Math.max(0, place - s) / GRID;
      const i = Math.floor(at);
      return seconds[i] + (seconds[i + 1] - seconds[i]) * (at - i);
    };
    return within.map((note) => {
      const entry = secondsTo(note.entry);
      const seen = secondsTo(Math.min(note.entry, note.crest ?? Infinity));
      let i = Math.floor(Math.max(0, note.entry - s) / GRID);
      while (i > 0 && speeds[i - 1] > speeds[i] + 0.01) i -= 1;
      return { note, entry, seen, slowing: Math.min(entry, seconds[i]) };
    });
  }

  /** The corner the car is slowing for now, or null. */
  slowingFor(s, speed) {
    const front = this.corners.find((corner) => corner.entry > s);
    return front && this.ahead([front], s, speed)[0]?.slowing === 0 ? front : null;
  }

  /** Where the car will be `later` seconds from now, and its speed there. One that stands still stays. */
  after(later, s, speed) {
    if (speed < STILL) return { s, speed };
    const speeds = this.speeds(s, speed, s + FAR);
    const seconds = secondsAlong(speeds);
    let i = 0;
    while (i < seconds.length - 2 && seconds[i + 1] <= later) i += 1;
    const share = (later - seconds[i]) / (seconds[i + 1] - seconds[i]);
    const then = speeds[i] + (speeds[i + 1] - speeds[i]) * share;
    return { s: s + GRID * i + ((speeds[i] + then) / 2) * (later - seconds[i]), speed: then };
  }

  /** Predicted speed every GRID metres from `s` to just past `to`, for a car now at `speed`. */
  speeds(s, speed, to) {
    const speeds = this.limits(s, to);
    speeds[0] = speed;
    const gain = this.steady < STEADY ? SPEEDING_UP : HOLDING;
    for (let i = 1; i < speeds.length; i += 1) {
      const fastest = change(speeds[i - 1], gain);
      speeds[i] = Math.max(Math.min(speeds[i], fastest), change(speeds[i - 1], -HARDEST));
    }
    return speeds;
  }

  /** The most this driver would do every GRID metres: slow enough for each corner, and for slowing to the next. */
  limits(from, to) {
    const limits = new Array(Math.floor((to - from) / GRID) + 2).fill(this.cruise);
    for (const { entry, exit, radius } of this.corners) {
      if (exit < from || entry > to + GRID) continue;
      const limit = Math.max(CREEP, Math.sqrt(this.sideways * radius));
      const last = Math.min(limits.length - 1, Math.floor((exit - from) / GRID));
      for (let i = Math.max(0, Math.floor((entry - from) / GRID)); i <= last; i += 1) {
        limits[i] = Math.min(limits[i], limit);
      }
    }
    for (let i = limits.length - 2; i >= 0; i -= 1) {
      limits[i] = Math.min(limits[i], change(limits[i + 1], SLOWING * this.sideways));
    }
    return limits;
  }
}

/** The speed after GRID metres of speeding up, or of slowing down if `rate` is negative. */
const change = (speed, rate) => Math.sqrt(Math.max(0, speed * speed + 2 * rate * GRID));

/** Seconds from the first of `speeds` to each. */
function secondsAlong(speeds) {
  const seconds = [0];
  for (let i = 1; i < speeds.length; i += 1) {
    seconds.push(seconds[i - 1] + (2 * GRID) / Math.max(1, speeds[i - 1] + speeds[i]));
  }
  return seconds;
}
