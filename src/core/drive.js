import { distance } from "./geo.js";
import { pointAt } from "./path.js";
import { Caller } from "./caller.js";
import { joinCrests } from "./crests.js";
import { hasCrest } from "./notes.js";
import { Tracker } from "./tracker.js";
import { joinTurns } from "./turns.js";

const WORST_ACCURACY = 50; // metres; vaguer fixes cannot place a car on a bend
const COAST = 6; // seconds to go on along the predicted drive after the last good fix
const FORGET = 8; // seconds off notes after which corners ahead are called afresh
const AT_START = 30; // metres from the start that count as waiting there
const FINISH = 25; // metres from the end that count as arriving
const SHOWN = 4;

/** One run of a route: fixes and clock ticks in, what to show and say out. */
export class Drive {
  #route;
  #notes; // the corners, and any crests and turns between them, in road order
  #tracker;
  #caller;
  #s = 0;
  #speed = 0;
  #place = null; // last reliable { s, speed, time }
  #lastFix = null;
  #lastGoodTime = null;
  #status = "waiting";
  #started = null;
  #point = null;
  #heading = null;
  #stats = { distance: 0, time: 0, topSpeed: 0, called: 0 };

  /** `route.crests` and `route.turns` are optional. `seconds(text)` tells how long the voice takes, if that is known. */
  constructor(route, { wording = "numeric", seconds } = {}) {
    this.#route = route;
    this.#notes = joinTurns(joinCrests(route.corners, route.crests ?? []), route.turns ?? []);
    this.#tracker = new Tracker(route.path);
    this.#caller = new Caller(this.#notes, wording, { corners: route.corners, seconds });
  }

  step({ time, fix = null, busy = false }) {
    this.#started ??= time;
    const finished = this.#status === "finished";
    if (!finished) this.#stats.time = time - this.#started;
    if (fix && !finished) this.#takeFix(fix);

    if (!finished && this.#lastGoodTime !== null && time - this.#lastGoodTime > COAST) {
      this.#status = "weak-gps";
    }

    let say = null;
    if (this.#status === "on") {
      const { s, speed, time: seen } = this.#place;
      const now = this.#caller.pace.after(Math.max(0, time - seen), s, speed);
      // Small corrections must not make the countdown run backwards.
      const wobble = this.#s - now.s;
      this.#s = Math.min(this.#route.path.length, wobble > 0 && wobble < 15 ? this.#s : now.s);
      const here = pointAt(this.#route.path, this.#s);
      this.#point = here.point;
      this.#heading = here.heading;

      if (this.#s >= this.#route.path.length - FINISH) this.#status = "finished";
      else say = this.#caller.step({ s: this.#s, speed: now.speed, time, busy });
    } else if (fix && this.#isWaitingAtStart()) {
      say = this.#caller.open({ time, busy });
    }
    if (say) this.#stats.called = this.#caller.called;

    return {
      status: this.#status,
      s: this.#s,
      speed: this.#speed,
      point: this.#point,
      heading: this.#heading,
      next: this.#status === "on" ? this.#ahead() : [],
      say,
      stats: { ...this.#stats },
    };
  }

  #takeFix(fix) {
    if (!(fix.accuracy <= WORST_ACCURACY)) {
      if (this.#lastGoodTime === null) this.#status = "weak-gps";
      return;
    }
    if (this.#lastFix && fix.time <= this.#lastFix.time) return;

    const previous = this.#lastFix;
    const moved = previous ? distance(previous.point, fix.point) : 0;
    const elapsed = previous ? fix.time - previous.time : 0;
    const { status, s } = this.#tracker.step(fix);
    this.#speed = fix.speed ?? this.#tracker.speed ?? 0;
    this.#stats.topSpeed = Math.max(this.#stats.topSpeed, this.#speed);
    // While parked, GPS wander is not distance travelled.
    if (this.#speed > 1 && moved < Math.max(50, elapsed * 90)) this.#stats.distance += moved;

    this.#lastFix = fix;
    this.#lastGoodTime = fix.time;
    this.#point = fix.point;
    this.#heading = fix.heading ?? this.#heading;

    if (status === "on") {
      if (this.#place && this.#status !== "on" && fix.time - this.#place.time > FORGET) {
        this.#caller.rewind(s, fix.time);
        this.#s = s;
      }
      this.#place = { s, speed: this.#speed, time: fix.time };
      this.#caller.pace.learn(this.#place);
    }
    this.#status = status;
  }

  #isWaitingAtStart() {
    if (this.#status !== "locating" || this.#place) return false;
    return distance(this.#point, this.#route.path.points[0]) < AT_START;
  }

  /** The next corners and turns, each with the distance to a crest before or in it, if that is still ahead. */
  #ahead() {
    const next = [];
    let crest = null;
    for (const note of this.#notes) {
      if (note.exit <= this.#s || note.muted) continue;
      if (note.kind === "crest") {
        crest ??= note.entry - this.#s;
        continue;
      }
      if (hasCrest(note) && note.crest > this.#s) crest ??= note.crest - this.#s;
      next.push({
        corner: note,
        distance: Math.max(0, note.entry - this.#s),
        crest,
        called: this.#caller.status(note.id) === "called",
      });
      crest = null;
      if (next.length === SHOWN) break;
    }
    return next;
  }
}
