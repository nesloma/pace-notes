import { distance } from "./geo.js";
import { pointAt } from "./path.js";
import { Caller } from "./caller.js";
import { Tracker } from "./tracker.js";

const WORST_ACCURACY = 50; // metres; vaguer fixes cannot place a car on a bend
const COAST = 3; // seconds to dead-reckon after the last good fix
const FORGET = 8; // seconds off notes after which corners ahead are called afresh
const FINISH = 25; // metres from the end that count as arriving
const SHOWN = 4;

/** One run of a route: fixes and clock ticks in, what to show and say out. */
export class Drive {
  #route;
  #tracker;
  #caller;
  #s = 0;
  #speed = 0;
  #place = null; // last reliable { s, time }
  #lastFix = null;
  #lastGoodTime = null;
  #status = "waiting";
  #started = null;
  #point = null;
  #heading = null;
  #stats = { distance: 0, time: 0, topSpeed: 0, called: 0 };

  constructor(route, { wording = "numeric" } = {}) {
    this.#route = route;
    this.#tracker = new Tracker(route.path);
    this.#caller = new Caller(route.corners, wording);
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
      const elapsed = Math.min(COAST, Math.max(0, time - this.#place.time));
      const reached = this.#place.s + this.#speed * elapsed;
      // Small corrections must not make the countdown run backwards.
      const wobble = this.#s - reached;
      this.#s = Math.min(this.#route.path.length, wobble > 0 && wobble < 15 ? this.#s : reached);
      const here = pointAt(this.#route.path, this.#s);
      this.#point = here.point;
      this.#heading = here.heading;

      if (this.#s >= this.#route.path.length - FINISH) this.#status = "finished";
      else say = this.#caller.step({ s: this.#s, speed: this.#speed, time, busy });
      if (say) this.#stats.called += say.corners.length;
    }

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
        this.#caller.rewind(s);
        this.#s = s;
      }
      this.#place = { s, time: fix.time };
    }
    this.#status = status;
  }

  #ahead() {
    const next = [];
    for (const corner of this.#route.corners) {
      if (corner.exit <= this.#s || corner.muted) continue;
      next.push({
        corner,
        distance: Math.max(0, corner.entry - this.#s),
        called: this.#caller.status(corner.id) === "called",
      });
      if (next.length === SHOWN) break;
    }
    return next;
  }
}
