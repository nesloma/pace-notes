import { clamp, travel } from "./geo.js";
import { GRID, Pace, SPEEDING_UP } from "./pace.js";
import { pointAt } from "./path.js";

const TICK = 0.1; // seconds

/** A car that drives a route by itself, as `Pace` expects of a driver it has not yet seen, and reports GPS fixes. */
export class SimCar {
  /** `noise` is the standard deviation of the position error in metres, per axis. */
  constructor(route, { seed = 1, noise = 0 } = {}) {
    this.path = route.path;
    this.limits = new Pace(route.corners).limits(0, route.path.length);
    this.noise = noise;
    this.random = randomNumbers(seed);
    this.time = 0;
    this.s = 0;
    this.speed = 0;
  }

  step(dt) {
    this.time += dt;
    let left = dt;
    while (left > 1e-9 && this.s < this.path.length) {
      const tick = Math.min(TICK, left);
      this.speed = Math.min(this.speed + SPEEDING_UP * tick, this.limitAt(this.s));
      this.s = Math.min(this.path.length, this.s + this.speed * tick);
      left -= tick;
    }
    const finished = this.s >= this.path.length;
    if (finished) this.speed = 0;
    return { s: this.s, speed: this.speed, fix: this.fix(), finished };
  }

  limitAt(s) {
    const at = s / GRID;
    const i = Math.min(Math.floor(at), this.limits.length - 2);
    return this.limits[i] + (this.limits[i + 1] - this.limits[i]) * clamp(at - i, 0, 1);
  }

  fix() {
    const { point, heading } = pointAt(this.path, this.s);
    const east = this.noise * this.gaussian();
    const north = this.noise * this.gaussian();
    return {
      point: travel(travel(point, 90, east), 0, north),
      accuracy: Math.max(5, this.noise * 1.5),
      speed: this.speed,
      heading,
      time: this.time,
    };
  }

  gaussian() {
    const size = Math.sqrt(-2 * Math.log(1 - this.random()));
    return size * Math.cos(2 * Math.PI * this.random());
  }
}

/** Repeatable random numbers in [0, 1) (Park-Miller). */
export function randomNumbers(seed) {
  let state = (Math.abs(Math.floor(seed)) % 2147483646) + 1;
  const next = () => {
    state = (state * 48271) % 2147483647;
    return (state - 1) / 2147483646;
  };
  next();
  return next;
}
