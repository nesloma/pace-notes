import { clamp, distance, heading, turnBetween } from "./geo.js";
import { placesNear, pointAt } from "./path.js";

/**
 * Where on the route is the car?
 *
 * Several guesses are kept at once, each a distance along the path, a direction
 * of travel (+1 along the route, -1 against it) and a running cost. Every fix
 * extends each guess to the places near the fix, or lets it coast at a price.
 * Costs are squared standard deviations; the cheapest guess always costs 0.
 */

const FIT_LIMIT = 10; // a place that explains a fix worse than this is not a match
const MISS = 8; // cost of ignoring a fix and coasting
const JUMP = 22; // cost of appearing somewhere unrelated
const FLIP = 20; // cost of turning round: more than two missed fixes, as when the route itself turns round
const AGAINST = 3; // cost of starting out against the route...
const AGAINST_PER_FIX = 0.3; // ...and of carrying on that way
const NOT_AT_START = 3; // cost of first appearing far along the route
const HOPELESS = 30; // guesses this much worse than the best are dropped
const MAX_GUESSES = 8;

const RIVAL_GAP = 30; // metres: closer guesses describe the same place
const SURE = 6; // lead over every rival needed to claim a position
const SURE_ENOUGH = 2.5; // lead needed to keep it, or to claim it after a long wait
const LONG_WAIT = 300; // metres driven without a claim
const LOST_AFTER = 3; // unmatched fixes in a row
const USELESS_ACCURACY = 100; // metres
const MOVING = 2.5; // m/s; below this a heading means nothing
const BASELINE = 6; // seconds of fixes used to work out missing speed or heading

export class Tracker {
  constructor(path) {
    this.path = path;
    this.closed = path.length > 200 && distance(path.points[0], path.points.at(-1)) < 40;
    this.guesses = []; // { s, dir, cost, variance, run, misses, lateral }, best first
    this.recent = []; // believable fixes from the last few seconds
    this.time = null;
    this.speed = 0;
    this.unmatched = 0;
    this.waited = 0; // metres since a position was last claimed
    this.located = false; // has ever been "on"
    this.result = { status: "locating", s: 0, lateral: null };
  }

  step(fix) {
    const dt = this.time === null ? 0 : fix.time - this.time;
    if (this.time !== null && dt <= 0) return this.result;
    if (!(fix.accuracy <= USELESS_ACCURACY)) return this.result;

    const sigma = Math.hypot(6, fix.accuracy * 0.7);
    const motion = this.measureMotion(fix, sigma, dt);
    const travelled = ((this.speed + motion.speed) / 2) * dt;
    const drift = (0.5 + 0.1 * motion.speed + 0.5 * dt + (motion.derived ? 2 : 0)) * dt;
    this.time = fix.time;
    this.speed = motion.speed;

    const coasted = this.guesses.map((guess) => ({
      ...guess,
      s: this.wrap(guess.s + guess.dir * travelled),
      variance: guess.variance + drift * drift,
    }));
    const matched = this.match(fix, sigma, motion, coasted, travelled);
    this.unmatched = matched.length ? 0 : this.unmatched + 1;
    const missed = coasted.map((g) => ({ ...g, cost: g.cost + MISS, misses: g.misses + 1 }));
    this.guesses = this.unmatched >= LOST_AFTER ? [] : prune([...matched, ...missed]);

    this.result = this.judge(sigma, travelled);
    if (!this.guesses.length || this.guesses[0].misses === 0) this.recent.push(fix);
    return this.result;
  }

  /** Speed and heading from the device, or from the last few fixes if it gives none. */
  measureMotion(fix, sigma, dt) {
    while (this.recent.length > 1 && fix.time - this.recent[0].time > BASELINE) this.recent.shift();
    const hasSpeed = fix.speed !== null && fix.speed >= 0;
    const hasHeading = fix.heading !== null && fix.heading >= 0;
    let speed = hasSpeed ? fix.speed : 0;
    let compass = hasHeading ? fix.heading : null;
    let chord = 0; // metres over which a derived heading was measured
    let blur = 0; // degrees of doubt in it

    const since = this.recent[0];
    if (since && (!hasSpeed || !hasHeading)) {
      const gap = distance(since.point, fix.point);
      const noise = sigma * 1.4;
      if (!hasSpeed) {
        // Noise alone makes a parked car seem to move, so take its share out.
        speed = Math.sqrt(Math.max(0, gap * gap - noise * noise)) / (fix.time - since.time);
        if (this.recent.length > 1) speed = clamp(speed, this.speed - 8 * dt, this.speed + 8 * dt);
      }
      if (!hasHeading && gap > noise * 1.5) {
        compass = heading(since.point, fix.point);
        chord = gap;
        blur = (57 * noise) / gap;
      }
    }
    if (speed < MOVING) compass = null;
    return { speed, compass, chord, blur, derived: !hasSpeed };
  }

  /** Every place and direction that explains this fix, reached the cheapest way. */
  match(fix, sigma, motion, coasted, travelled) {
    // GPS error drifts slowly, so fixes in quick succession are largely the
    // same evidence repeated, above all in a parked car.
    const weight = clamp(travelled / 25, 0.05, 0.4);
    const matched = [];
    for (const place of placesNear(this.path, fix.point, sigma * Math.sqrt(FIT_LIMIT))) {
      for (const dir of [1, -1]) {
        const fit = (place.lateral / sigma) ** 2 + this.headingCost(place, dir, motion);
        if (fit > FIT_LIMIT) continue;
        const from = this.cheapestOrigin(place.s, dir, coasted, sigma);
        matched.push({
          s: from.s,
          dir,
          cost: from.cost + fit * weight + (dir < 0 ? AGAINST_PER_FIX : 0),
          variance: from.variance,
          run: from.run,
          misses: 0,
          lateral: place.lateral,
        });
      }
    }
    return matched;
  }

  headingCost(place, dir, { compass, chord, blur }) {
    if (compass === null) return 0;
    let expected = place.heading;
    if (chord) {
      // A derived heading looks back over the last stretch, so compare like with like.
      const back = pointAt(this.path, place.s - dir * chord).point;
      const here = pointAt(this.path, place.s).point;
      if (distance(back, here) > chord / 4) expected = heading(back, here) + (dir < 0 ? 180 : 0);
    }
    const error = Math.abs(turnBetween(dir > 0 ? expected : expected + 180, compass));
    return (Math.max(0, error - 10) / (25 + blur)) ** 2;
  }

  cheapestOrigin(s, dir, coasted, sigma) {
    const noise = sigma * sigma;
    const fresh = { s, variance: noise, run: 0 };
    if (!coasted.length) {
      const expected = this.result.s; // the start, or where the route was left
      const far = Math.min(1, Math.abs(s - expected) / 1000);
      return { ...fresh, cost: NOT_AT_START * far + (dir < 0 ? AGAINST : 0) };
    }
    let best = { ...fresh, cost: JUMP + (dir < 0 ? AGAINST : 0) };
    for (const guess of coasted) {
      const surprise = this.gap(guess.s, s);
      const cost = guess.cost + surprise ** 2 / (guess.variance + noise);
      if (guess.dir === dir) {
        if (cost >= best.cost) continue;
        // Blend prediction and measurement by how much each is trusted.
        const gain = guess.variance / (guess.variance + noise);
        best = {
          s: this.wrap(guess.s + gain * surprise),
          variance: guess.variance * (1 - gain),
          run: guess.run + dir * this.gap(guess.before, guess.s + gain * surprise),
          cost,
        };
      } else if (cost + FLIP < best.cost) {
        best = { ...fresh, cost: cost + FLIP };
      }
    }
    return best;
  }

  judge(sigma, travelled) {
    const previous = this.result;
    const best = this.guesses[0];
    if (!best) {
      const status = this.unmatched >= LOST_AFTER ? "off" : "locating";
      return { status, s: previous.s, lateral: null };
    }
    for (const guess of this.guesses) guess.before = guess.s;

    const rival = this.guesses.find(
      (guess) => guess.dir !== best.dir || Math.abs(guess.s - best.s) > RIVAL_GAP,
    );
    const lead = rival ? rival.cost : Infinity;
    const wanted = best.dir > 0 ? "on" : "wrong-way";
    const step = Math.abs(this.gap(previous.s, best.s));
    const holding = previous.status === wanted && step < travelled + RIVAL_GAP;
    const needed = holding || this.waited > LONG_WAIT ? SURE_ENOUGH : SURE;
    const moved = best.run > (best.dir > 0 ? 10 : 20) + sigma;
    // On a loop, a car waiting just behind the start is not about to finish.
    const tail = this.path.length - Math.min(200, this.path.length / 4);
    const tooSoon = this.closed && !this.located && best.dir > 0 && best.s > tail;

    let status = "locating";
    if (lead >= needed && (moved || holding) && !tooSoon && best.misses < LOST_AFTER) status = wanted;
    if (status === "on") this.located = true;
    this.waited = status === "locating" ? this.waited + travelled : 0;

    // Small corrections never move the car backwards.
    const back = previous.s - best.s;
    const hold = status === "on" && holding && back > 0 && back < RIVAL_GAP;
    return { status, s: hold ? previous.s : best.s, lateral: best.lateral };
  }

  // Until the car is first located, a loop has no ends: s runs from its finish to its start.
  wrap(s) {
    const { length } = this.path;
    if (!this.closed || this.located) return clamp(s, 0, length);
    return s < 0 ? s + length : s > length ? s - length : s;
  }

  gap(from, to) {
    const { length } = this.path;
    const plain = to - from;
    if (!this.closed || this.located || Math.abs(plain) <= length / 2) return plain;
    return plain > 0 ? plain - length : plain + length;
  }
}

function prune(guesses) {
  const kept = [];
  for (const guess of guesses.sort((a, b) => a.cost - b.cost)) {
    if (kept.length === MAX_GUESSES || guess.cost > guesses[0].cost + HOPELESS) break;
    const same = (other) => other.dir === guess.dir && Math.abs(other.s - guess.s) < RIVAL_GAP / 2;
    if (!kept.some(same)) kept.push(guess);
  }
  const lowest = kept.length ? kept[0].cost : 0;
  return kept.map((guess) => ({ ...guess, cost: guess.cost - lowest }));
}
