import { INTO, hasCrest, phraseFor, speechSeconds, warningFor } from "./notes.js";
import { Pace } from "./pace.js";

const REACTION = 1.2; // seconds between hearing a note and acting on it
const SETTLE = 1; // seconds before a corner by which to be ready even if there is no slowing to do
const SLACK = 0.25; // seconds: start this early, as no prediction is exact...
const SLACK_IF_NEXT = 2; // ...and this early if no other corner comes first
const LINK_WITHIN = 1; // seconds: a shorter silence than this is not worth breaking a phrase for
const TURNING_IN = 1; // seconds from the start of a corner in which to hear of another is confusing
const PAUSE = 0.5; // seconds: gap between phrases, and time for a voice to report busy
const TOO_SOON = 7; // seconds before a corner at which its note need not come yet
const FADES = 9; // seconds after which a note is worth hearing again; twice as many after each time
const AT_THE_START = 110; // metres; a corner this near cannot wait until the car's place is known
const MIN_TALKING_SPEED = 2; // m/s; below this the car is parked or in a queue
const STUCK_AFTER = 2; // seconds that a voice may be busy beyond twice the time its phrase takes

const WARN_WITHIN = 25; // seconds before a turn from which to give early word of it...
const WARN_BEFORE = 125; // ...metres before it, nearer than which its own call is early enough...
const QUIET = 4; // ...and seconds of silence that must be left before the next phrase

const TIGHT = 3; // the gentlest grade that counts as tight

const MAX_CHAIN = 3; // corners in one phrase
const LOOKAHEAD = 2 * MAX_CHAIN; // notes considered when deciding how early to start

const isCrest = (note) => note.kind === "crest";
const isTurn = (note) => note.kind === "turn";
const isCorner = (note) => !isCrest(note) && !isTurn(note);

/**
 * Decides what to say and when. Each unmuted corner is called once or marked
 * missed. One that needs slowing down for is called again if its note has faded.
 * A turn is called like a corner, and where there is time for it early word of it
 * is given as well.
 */
export class Caller {
  /**
   * `notes` are corners, crests and turns in the order of the road (see joinCrests and
   * joinTurns). `corners` are all the car slows for, those that are junctions too.
   * `seconds` tells how long the voice takes to say a text.
   */
  constructor(notes, wording, { corners = notes.filter(isCorner), seconds = speechSeconds } = {}) {
    this.wording = wording;
    this.seconds = seconds;
    this.pace = new Pace(corners);
    this.notes = notes.filter((note) => !note.muted);
    this.states = this.notes.map(() => "pending");
    this.heard = new Map(); // note id to { end, times }: when it was last said, to its end, and how often
    this.warned = new Set(); // ids of turns of which early word was given
    this.next = 0; // everything before this is behind the car
    this.lastCall = null; // time of the last phrase
    this.patience = null; // time from which a voice that is still busy must be stuck
  }

  /** How many different corners have been called. */
  get called() {
    return this.notes.filter((note) => isCorner(note) && this.heard.has(note.id)).length;
  }

  /** Muted corners stay "pending": they are never called and never missed. */
  status(id) {
    const index = this.notes.findIndex((note) => note.id === id);
    return index < 0 ? "pending" : this.states[index];
  }

  /** Makes every corner that starts beyond `s` callable again, unless the driver has only just heard it. */
  rewind(s, time) {
    this.notes.forEach((note, i) => {
      if (note.entry <= s || this.isFresh(note, time)) return;
      this.states[i] = "pending";
      this.warned.delete(note.id);
    });
  }

  /** Corners passed before the car could be placed on the route: said once, before it sets off. */
  open({ time, busy }) {
    const near = this.notes.filter((note) => note.entry < AT_THE_START).slice(0, MAX_CHAIN);
    if (this.isSpeaking(busy, time) || this.next > 0 || !near.length || this.states[0] !== "pending") return null;
    return this.call(near, phraseFor(near, this.wording), time);
  }

  step({ s, speed, time, busy }) {
    this.moveTo(s);
    if (this.isSpeaking(busy, time) || !(speed >= MIN_TALKING_SPEED)) return null;

    const front = this.pace.slowingFor(s, speed);
    const ahead = this.unsaid(s, speed, time);
    while (ahead.length) {
      const chain = this.chainLength(ahead);
      const startIn = this.startIn(ahead, chain);
      if (startIn > this.slack(ahead, chain)) return this.warn(ahead, startIn, s, time);
      if (this.wouldMislead(ahead.slice(0, chain), front)) return null;

      const fit = this.bestFit(ahead.slice(0, chain));
      if (fit) return this.call(fit.notes, fit.text, time);
      // Too late even for the brief form.
      const index = this.notes.indexOf(ahead.shift().note);
      if (this.states[index] === "pending") this.states[index] = "missed";
    }
    return null;
  }

  /** The car may turn out not to have come as far as it was thought to be. */
  moveTo(s) {
    for (; this.next > 0 && this.notes[this.next - 1].entry > s; this.next -= 1) {
      if (this.states[this.next - 1] === "missed") this.states[this.next - 1] = "pending";
    }
    for (; this.next < this.notes.length && this.notes[this.next].entry <= s; this.next += 1) {
      if (this.states[this.next] === "pending") this.states[this.next] = "missed";
    }
  }

  /** Whether to keep quiet for the last phrase. A voice still busy long after it is stuck, and is not waited for. */
  isSpeaking(busy, time) {
    this.patience ??= time + 2 * STUCK_AFTER; // it may be saying that the notes are ready
    const sinceCall = this.lastCall === null ? Infinity : time - this.lastCall;
    return (busy && time < this.patience) || (sinceCall >= 0 && sinceCall < PAUSE);
  }

  /** `notes` are what the phrase covers, which may be more than it has time to mention. */
  call(notes, text, time) {
    const seconds = this.seconds(text);
    for (const note of notes) {
      this.states[this.notes.indexOf(note)] = "called";
      this.heard.set(note.id, { end: time + seconds, times: (this.heard.get(note.id)?.times ?? 0) + 1 });
    }
    this.lastCall = time;
    this.patience = time + 2 * seconds + STUCK_AFTER;
    return { text, corners: notes.filter(isCorner) };
  }

  /** Early word of the next turn, if it is some way off and nothing else has to be said for `room` seconds. */
  warn(ahead, room, s, time) {
    const turn = this.notes.slice(this.next).find(isTurn);
    const place = ahead.find(({ note }) => note === turn);
    if (!place || turn.way === "finish" || this.warned.has(turn.id) || this.heard.has(turn.id)) return null;
    const metres = turn.entry - s;
    if (place.entry > WARN_WITHIN || metres < WARN_BEFORE) return null;
    const text = warningFor(turn, metres);
    if (this.seconds(text) + QUIET > room) return null;
    this.warned.add(turn.id);
    return this.call([], text, time);
  }

  /** The next notes with something to say, and the seconds until each must have been said. */
  unsaid(s, speed, time) {
    return this.pace
      .ahead(this.notes.slice(this.next, this.next + LOOKAHEAD), s, speed)
      .map((place) => ({ ...place, ready: Math.min(place.slowing, place.seen - SETTLE) - REACTION }))
      .filter((place) => {
        const state = this.states[this.notes.indexOf(place.note)];
        return state === "pending" || (state === "called" && this.hasFaded(place, time));
      });
  }

  /** Heard long before it is needed, with slowing to come and time to say it again first. */
  hasFaded({ note, entry, slowing, ready }, time) {
    if (isCrest(note) || entry - slowing < 1 || slowing < this.speech([{ note }])) return false;
    return !this.isFresh(note, time + ready);
  }

  /** Whether its last call still counts: for longer after each, or in a queue one corner would sound like several. */
  isFresh(note, time) {
    const last = this.heard.get(note.id);
    return !!last && time - last.end <= FADES * 2 ** (last.times - 1);
  }

  /** Seconds to say these full notes in one phrase. */
  speech(ahead) {
    return this.seconds(phraseFor(ahead.map(({ note }) => note), this.wording));
  }

  /**
   * How many notes share this phrase: those whose own call would have to
   * start before it ends, or so soon after that one phrase is easier to
   * follow. And those that the road runs straight into, or that a crest in the
   * corner before hides, if theirs would have to start before the car has
   * turned into that corner.
   */
  chainLength(ahead) {
    let count = 1;
    let corners = isCrest(ahead[0].note) ? 0 : 1;
    while (count < ahead.length && corners < MAX_CHAIN) {
      const [previous, next] = [ahead[count - 1], ahead[count]];
      const end = Math.max(ahead[0].ready, this.speech(ahead.slice(0, count)));
      const start = next.ready - this.speech([next]);
      const runsOn = next.note.entry - previous.note.exit <= INTO;
      const isHidden = hasCrest(previous.note) && next.note.crest === previous.note.crest;
      if (start > end + LINK_WITHIN && !((runsOn || isHidden) && start < previous.entry + TURNING_IN)) break;
      count += 1;
      if (!isCrest(next.note)) corners += 1;
    }
    return count;
  }

  /**
   * Seconds until this phrase must start. Notes queue for one voice, so each
   * later one needs everything up to and including itself said by the time it
   * must be ready.
   */
  startIn(ahead, chain) {
    const starts = ahead.map(({ ready }, i) => {
      const said = ahead.slice(0, Math.max(chain, i + 1));
      return ready - this.speech(said) - (i < chain ? 0 : PAUSE);
    });
    return Math.min(...starts);
  }

  /**
   * Seconds this phrase may start before it must. More if the car has already
   * reached the corner in front, as long as nothing in it would come too soon.
   */
  slack(ahead, chain) {
    const isNext = ahead[0].note === this.notes[this.next];
    const lead = ahead[chain - 1].entry - this.speech(ahead.slice(0, chain));
    return isNext && lead < TOO_SOON ? SLACK_IF_NEXT : SLACK;
  }

  /** Whether a driver slowing for the corner in front would take a tight one, or a turn, in this phrase for that. */
  wouldMislead(chain, front) {
    if (!front || chain[0].note === front || chain[0].note.corners?.includes(front.id)) return false;
    return chain.some(({ note }) => (isTurn(note) || note.tightGrade <= TIGHT) && note.entry - front.exit > INTO);
  }

  /**
   * The most useful phrase that still ends before the first corner: cover as
   * many of the chained notes as possible, in full if there is time to react.
   * In brief there is no time for crests.
   */
  bestFit(chain) {
    for (let count = chain.length; count > 0; count -= 1) {
      const covered = chain.slice(0, count);
      const corners = covered.filter(({ note }) => !isCrest(note));
      for (const brief of corners.length ? [false, true] : [false]) {
        const said = brief ? corners : covered;
        const text = phraseFor(said.map(({ note }) => note), this.wording, { brief });
        if (this.seconds(text) <= said[0].entry - (brief ? 0 : REACTION)) {
          return { text, notes: covered.map(({ note }) => note) };
        }
      }
    }
    return null;
  }
}
