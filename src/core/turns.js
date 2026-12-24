import { distance, heading, turnBetween } from "./geo.js";
import { placesNear, pointAt } from "./path.js";

/**
 * Turns: the junctions where a driver has to be told the way, from the written
 * directions that come with a route. Directions are optional: without them there
 * are no turns and everything else works as before.
 *
 * Each step of the directions is a stretch of road and what to do at the end of it.
 * On a loop, planned as separate legs with the U-turns cut out, the route may come to
 * that junction another way than the leg did, or leave it by another road. Then the
 * road's own shape says which way to turn.
 *
 * Turn = { id, kind: "turn", way, roundabout: null | exit to take, 0 if not numbered,
 *          road: null | name, entry, exit, at, heading, corners: [ids], muted, crest }
 * `corners` are those that are the junction itself, so that the turn is called in their place.
 */

const AT_JUNCTION = 12; // metres between where the directions and the route have a junction
const LEG = 15; // metres either side of a junction that show how the road goes into and out of it
const SAME_WAY = 45; // degrees
const BESIDE = 12; // metres from a junction to a corner that is part of it
const CROSSING = 60; // metres of a corner that lies within a junction
const GENTLE = 45; // degrees; where the road forks, a corner of more than this has a note of its own
const RING = 130; // metres before its exit in which a roundabout begins
const GAP = 30; // metres between the corners of a roundabout
const RAMP = 30; // metres of a slip road that show to which side it leaves...
const TO_A_SIDE = 5; // ...and degrees that it must turn there to be sure
const STRAIGHT = 25; // degrees, for what is not a turn...
const BEAR = 55; // ...and what is only bearing left or right...
const SHARP = 140; // ...and what is a sharp turn

const NUMBERS = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"];

/** `legs` is, for each separately planned part of the route, its steps in order: { text, points }. */
export function findTurns(path, corners, legs) {
  const turns = [];
  let last = { s: 0, along: 0 }; // where the route and the directions were last seen to agree
  for (const { text, at, to, from, along } of junctions(legs)) {
    const places = placesNear(path, at, AT_JUNCTION)
      .filter(({ s }) => s >= last.s - 1)
      .map(({ s }) => ({ s, off: Math.abs(s - (last.s + along - last.along)) }))
      .sort((a, b) => a.off - b.off);
    const isAsNamed = ({ s }) => Math.abs(turnBetween(heading(at, to), wayOn(path, s))) <= SAME_WAY;
    const place = places.find(isAsNamed);
    if (place) last = { s: place.s, along };
    else if (!places.length) continue;

    const { s } = place ?? places[0];
    const isAsPlanned = !!place && !!from && Math.abs(turnBetween(heading(from, at), wayIn(path, s))) <= SAME_WAY;
    const turn = turnAt(path, corners, s, place ? readDirection(text) : null, isAsPlanned);
    // Off the directions, only a real corner is sure to be a turn.
    if (!turn || (!place && (!turn.corners.length || turn.way.startsWith("bear")))) continue;

    // Two steps for one bend, as across a divided road: one turn, onto the road it ends on.
    const same = turns.find((other) => turn.corners.some((id) => other.corners.includes(id)));
    if (!same) {
      const isTaken = turn.fork && turns.some((other) => other.corners.includes(turn.fork.id));
      const entry = isTaken ? s : turn.entry;
      turns.push({ ...turn, entry, exit: Math.max(entry, turn.exit) });
    } else {
      same.road = turn.road ?? same.road;
    }
  }
  turns.sort((a, b) => a.entry - b.entry || a.exit - b.exit);
  turns.push({ way: "finish", roundabout: null, road: null, entry: path.length, exit: path.length, corners: [] });
  return turns.map(({ way, roundabout, road, entry, exit, corners: own }, i) => {
    const { point, heading: compass } = pointAt(path, entry);
    return {
      id: `turn${i + 1}`, kind: "turn", way, roundabout, road, entry, exit,
      at: point, heading: Math.round(compass), corners: own, muted: false, crest: null,
    };
  });
}

/** Each junction of the directions: where, the road into and out of it, and metres of directions up to it. */
function junctions(legs) {
  const found = [];
  let along = 0;
  for (const steps of legs) {
    const line = steps.flatMap(({ points }) => points);
    let end = -1;
    steps.forEach(({ text, points }, i) => {
      for (let n = 0; n < points.length; n += 1) {
        end += 1;
        if (end > 0) along += distance(line[end - 1], line[end]);
      }
      // The last step of a leg ends where the leg does, not at a junction.
      if (end < 0 || i === steps.length - 1 || isNoTurn(text)) return;
      const at = line[end];
      const isAway = (point) => distance(point, at) >= LEG / 2;
      const to = line.slice(end + 1).find(isAway);
      if (to) found.push({ text, at, to, from: line.slice(0, end).findLast(isAway), along });
    });
  }
  return found;
}

/** The turn at `s`, or null if the road just goes on. `told` is what the directions say, if they are for this road. */
function turnAt(path, corners, s, told, isAsPlanned) {
  const isRound = (told?.roundabout ?? null) !== null;
  const ring = isRound ? ringCorners(corners, s) : [];
  const single = isRound ? null : corners.find((corner) => isAt(corner, s) && corner.exit - corner.entry <= CROSSING);
  const bend = turnBetween(wayIn(path, ring[0]?.entry ?? single?.entry ?? s), wayOn(path, single?.exit ?? s));
  const isTold = (isAsPlanned || s < LEG) && told?.way;
  let way = isTold ? told.way : wayFor(bend);
  if (way === "straight" && !isRound && !isTold) return null;
  if (way === "exit") {
    const ramp = turnBetween(wayIn(path, s, RAMP), wayOn(path, s, RAMP));
    if (Math.abs(ramp) >= TO_A_SIDE) way = ramp < 0 ? "exit left" : "exit right";
  }
  const own = isRound ? ring : junctionCorners(corners, s, way);
  // Where the road forks, first the fork and then its corner.
  const fork = own.length ? undefined : corners.find((corner) => isAt(corner, s) && corner.dir === sideOf(way));
  return {
    way,
    roundabout: isRound ? (isAsPlanned ? told.roundabout : 0) : null,
    road: told?.road ?? null,
    entry: fork ? Math.max(0, Math.min(s, fork.entry) - 1) : Math.min(s, ...own.map((corner) => corner.entry)),
    exit: fork ? 0 : Math.max(s, ...own.map((corner) => corner.exit)),
    corners: own.map(({ id }) => id),
    fork,
  };
}

/** What English directions say to do: { way: null | way, roundabout: null | number, road: null | name }, or null. */
export function readDirection(text) {
  const words = text.toLowerCase();
  const road = text.match(/ onto (.+?)(?:,| toward |$)/)?.[1] ?? null;
  const side = words.match(/\b(left|right)\b/)?.[1] ?? null;
  const way = () => {
    if (/\bu-turn\b/.test(words)) return "back";
    if (/^keep (left|right)\b/.test(words)) return `keep ${side}`;
    if (/\b(take|use) (the )?exit\b|\bramp\b/.test(words)) return side ? `exit ${side}` : "exit";
    if (side) return /\bsharp\b/.test(words) ? `sharp ${side}` : /\bslight\b|\bbear\b/.test(words) ? `bear ${side}` : side;
    return /\b(continue|straight|proceed)\b/.test(words) ? "straight" : null;
  };
  if (/\broundabout\b|\btraffic circle\b|\brotary\b/.test(words)) {
    const number = NUMBERS.findIndex((name) => words.includes(`${name} exit`)) + 1;
    return { way: number ? null : way(), roundabout: number, road };
  }
  const found = way();
  return found || road ? { way: found, roundabout: null, road } : null;
}

/** Notes with the turns among them, in road order, in place of the corners that are the junctions themselves. */
export function joinTurns(notes, turns) {
  const taken = new Set(turns.flatMap(({ corners }) => corners));
  const crestOf = (turn) => notes.find((note) => turn.corners.includes(note.id) && !note.muted)?.crest ?? null;
  return [...turns.map((turn) => ({ ...turn, crest: crestOf(turn) })), ...notes.filter((note) => !taken.has(note.id))]
    .sort((a, b) => a.entry - b.entry);
}

/** Parking and arriving are no junctions. */
const isNoTurn = (text) => !text.trim() || /\b(arrive|destination|park your car)\b/i.test(text);

const wayIn = (path, s, leg = LEG) =>
  heading(pointAt(path, Math.max(0, s - leg)).point, pointAt(path, Math.max(s, 1)).point);
const wayOn = (path, s, leg = LEG) =>
  heading(pointAt(path, Math.min(s, path.length - 1)).point, pointAt(path, Math.min(path.length, s + leg)).point);

function wayFor(bend) {
  const side = bend < 0 ? "left" : "right";
  const size = Math.abs(bend);
  if (size < STRAIGHT) return "straight";
  if (size < BEAR) return `bear ${side}`;
  return size < SHARP ? side : `sharp ${side}`;
}

const sideOf = (way) => (/left$/.test(way) ? "L" : /right$/.test(way) ? "R" : null);

const isAt = (corner, s) => corner.entry - BESIDE <= s && corner.exit + BESIDE >= s;

/** The corners that are the turn itself. */
function junctionCorners(corners, s, way) {
  const isFull = /^(sharp )?(left|right)$/.test(way);
  return corners.filter((corner) => {
    if (!isAt(corner, s)) return false;
    return way === "back" || (corner.dir === sideOf(way) && (isFull || corner.angle <= GENTLE));
  });
}

/** Into a roundabout, round it, and out again at `s`. */
function ringCorners(corners, s) {
  const own = [];
  let start = s;
  for (const corner of corners.filter(({ entry }) => entry <= s + BESIDE).reverse()) {
    if (corner.exit < start - GAP || corner.exit < s - RING) break;
    own.unshift(corner);
    start = Math.min(start, corner.entry);
  }
  return own;
}
