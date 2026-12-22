import { clamp, travel } from "./geo.js";
import { pointAt } from "./path.js";

const CRUISE = 20; // m/s
const CORNERING = 3; // m/s², comfortable sideways
const ACCELERATING = 2; // m/s²
const BRAKING = 2.5; // m/s²
const CREEP = 3; // m/s, the slowest any corner is taken
const GRID = 5; // metres
const TICK = 0.1; // seconds

/** A car that drives a route by itself and reports GPS fixes. */
export class SimCar {
  /** `noise` is the standard deviation of the position error in metres, per axis. */
  constructor(route, { seed = 1, noise = 0 } = {}) {
    this.path = route.path;
    this.limits = speedLimits(route);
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
      this.speed = Math.min(this.speed + ACCELERATING * tick, this.limitAt(this.s));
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

/** Speed allowed every GRID metres: slow enough for each corner and for braking to the next. */
function speedLimits({ path, corners }) {
  const limits = new Array(Math.ceil(path.length / GRID) + 1).fill(CRUISE);
  for (const { entry, exit, radius } of corners) {
    const speed = Math.max(CREEP, Math.sqrt(CORNERING * radius));
    const last = Math.min(limits.length - 1, Math.ceil(exit / GRID));
    for (let i = Math.max(0, Math.floor(entry / GRID)); i <= last; i += 1) {
      limits[i] = Math.min(limits[i], speed);
    }
  }
  for (let i = limits.length - 2; i >= 0; i -= 1) {
    limits[i] = Math.min(limits[i], Math.sqrt(limits[i + 1] ** 2 + 2 * BRAKING * GRID));
  }
  return limits;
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
