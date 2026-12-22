import { INTO, phraseFor, speechSeconds } from "./notes.js";

// These describe an unhurried driver and exist only to time speech. They are
// not advice, and nothing derived from them may be shown or spoken as a speed.
const REACTION = 1.2; // seconds between hearing a note and acting on it
const COMFORTABLE_BRAKING = 3; // m/s2
const COMFORTABLE_LATERAL = 3.5; // m/s2
const MIN_TALKING_SPEED = 2; // m/s; below this the car is parked or in a queue

const MAX_CHAIN = 3; // corners in one phrase
const LOOKAHEAD = 2 * MAX_CHAIN; // corners considered when deciding how early to start
const LINK_WITHIN = 2; // seconds: a shorter silence than this is not worth breaking a phrase for
const SLACK = 1; // seconds: start this early so that speeding up does not cost the full note
const PAUSE = 0.5; // seconds: gap between phrases, and time for a voice to report busy

/** Decides what to say and when. Each unmuted corner is called once or marked missed. */
export class Caller {
  constructor(corners, wording) {
    this.wording = wording;
    this.corners = corners.filter((corner) => !corner.muted);
    this.states = this.corners.map(() => "pending");
    this.next = 0; // everything before this has been called or missed
    this.lastCall = null; // time of the last phrase
  }

  /** Muted corners stay "pending": they are never called and never missed. */
  status(id) {
    const index = this.corners.findIndex((corner) => corner.id === id);
    return index < 0 ? "pending" : this.states[index];
  }

  /** Makes every corner that starts beyond `s` callable again. */
  rewind(s) {
    this.corners.forEach((corner, i) => {
      if (corner.entry <= s) return;
      this.states[i] = "pending";
      this.next = Math.min(this.next, i);
    });
  }

  step({ s, speed, time, busy }) {
    while (this.next < this.corners.length && this.corners[this.next].entry <= s) {
      this.settle(1, "missed");
    }
    const sinceCall = this.lastCall === null ? Infinity : time - this.lastCall;
    const justSpoke = sinceCall >= 0 && sinceCall < PAUSE;
    if (busy || justSpoke || !(speed >= MIN_TALKING_SPEED)) return null;

    while (this.next < this.corners.length) {
      const ahead = this.corners.slice(this.next, this.next + LOOKAHEAD);
      const chain = this.chainLength(ahead, s, speed);
      if (s < this.startPoint(ahead, chain, speed)) return null;

      const call = this.bestFit(ahead.slice(0, chain), s, speed);
      if (call) {
        this.settle(call.corners.length, "called");
        this.lastCall = time;
        return call;
      }
      this.settle(1, "missed"); // too late even for the brief form
    }
    return null;
  }

  settle(count, state) {
    for (let i = 0; i < count; i += 1) this.states[this.next + i] = state;
    this.next += count;
  }

  /** Metres covered while saying the corners' full notes. */
  speechRoad(corners, speed) {
    return speed * speechSeconds(phraseFor(corners, this.wording));
  }

  /**
   * How many corners share this phrase because their own call would come
   * before it ends, or so soon after that one phrase is easier to follow, or
   * because one corner runs straight into the next.
   */
  chainLength(ahead, s, speed) {
    let count = 1;
    for (let i = 1; i < Math.min(ahead.length, MAX_CHAIN); i += 1) {
      const phraseEnd = Math.max(
        readyPoint(ahead[0], speed),
        s + this.speechRoad(ahead.slice(0, count), speed),
      );
      const ownStart = readyPoint(ahead[i], speed) - this.speechRoad([ahead[i]], speed);
      const runsOn = count === i && ahead[i].entry - ahead[i - 1].exit <= INTO;
      if (runsOn || ownStart < phraseEnd + LINK_WITHIN * speed) count = i + 1;
    }
    return count;
  }

  /**
   * Where to start talking. The phrase should end by the first corner's ready
   * point; and since corners queue for one voice, each later corner needs
   * everything up to and including its own note said by its ready point.
   */
  startPoint(ahead, chain, speed) {
    let start = readyPoint(ahead[0], speed) - this.speechRoad(ahead.slice(0, chain), speed);
    for (let i = 1; i < ahead.length; i += 1) {
      const pause = i < chain ? 0 : PAUSE * speed;
      const speech = this.speechRoad(ahead.slice(0, i + 1), speed);
      start = Math.min(start, readyPoint(ahead[i], speed) - speech - pause);
    }
    return start - SLACK * speed;
  }

  /**
   * The most useful phrase that still ends before the first corner: cover as
   * many of the chained corners as possible, in full if there is time to react.
   */
  bestFit(chain, s, speed) {
    for (let count = chain.length; count > 0; count -= 1) {
      const corners = chain.slice(0, count);
      for (const brief of [false, true]) {
        const text = phraseFor(corners, this.wording, { brief });
        const end = s + speed * speechSeconds(text);
        const limit = corners[0].entry - (brief ? 0 : REACTION * speed);
        if (end <= limit) return { text, corners };
      }
    }
    return null;
  }
}

/** The last point by which a note must have been heard, to react and slow comfortably. */
function readyPoint(corner, speed) {
  const cornering = COMFORTABLE_LATERAL * corner.radius; // speed squared
  const braking = Math.max(0, speed * speed - cornering) / (2 * COMFORTABLE_BRAKING);
  return corner.entry - REACTION * speed - braking;
}
