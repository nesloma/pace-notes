import { GRADE_RADII, gradeForRadius } from "./corners.js";
import { clamp, distance, turnBetween } from "./geo.js";

/**
 * The driver's corrections to generated notes.
 *
 * Review = { at: [lng,lat], heading, changes: { dir, grade, shape, remark, muted } }
 * A crest's also has kind: "crest", and of its changes only `muted` counts.
 *
 * A review belongs to a place and a direction of travel, not to a corner id, so
 * it reappears on any later route round the same bend. Reviews are plain JSON.
 */

const MATCH_DISTANCE = 25; // metres
const MATCH_TURN = 45; // degrees
// Two apexes in a tight S can be under MATCH_DISTANCE apart, so saving one
// replaces an older review only when they are clearly the same apex.
const SAME_APEX = 10; // metres
const MAX_REMARK = 80;
const GENTLEST_SHAPE_GRADE = 2; // hairpins and squares are never gentler than this

/** Throws an Error with a readable message if a change is not allowed. */
export function makeReview(corner, changes) {
  const review = {
    at: [corner.at[0], corner.at[1]],
    heading: corner.heading,
    changes: checkChanges(changes),
  };
  return corner.kind === "crest" ? { kind: "crest", ...review } : review;
}

/** New crests, with `muted` set. */
export function reviewCrests(crests, reviews) {
  return crests.map((crest) => ({ ...crest, muted: reviewFor(reviews, crest)?.changes.muted ?? false }));
}

/** New corners with corrections applied; `reviewed`, `muted` and `remark` are always set. */
export function applyReviews(corners, reviews) {
  // Each review goes to its nearest corner only, but to every pass if the route
  // takes that corner more than once. If two want the same corner, the closer
  // wins, then the more recently saved.
  const winners = corners.map(() => null);
  for (const review of usable(reviews)) {
    const match = nearest(corners, review);
    if (!match) continue;
    const nearestCorner = corners[match.index];
    corners.forEach((corner, i) => {
      if (corner.dir !== nearestCorner.dir || !sameApex(corner, nearestCorner)) return;
      if (!winners[i] || match.metres <= winners[i].metres) {
        winners[i] = { review, metres: match.metres };
      }
    });
  }
  return corners.map((corner, i) => {
    const plain = { ...corner, reviewed: false, muted: false, remark: null };
    return winners[i] ? correct(plain, winners[i].review.changes) : plain;
  });
}

/** New list including `review`, replacing any earlier one for the same apex. */
export function putReview(reviews, review) {
  return [...usable(reviews).filter((old) => !sameApex(old, review)), review];
}

/** New list without the corner's review. */
export function removeReview(reviews, corner) {
  const list = usable(reviews);
  const match = nearest(list, corner);
  return list.filter((review, i) => i !== match?.index && !sameApex(review, corner));
}

export function reviewFor(reviews, corner) {
  const list = usable(reviews);
  const match = nearest(list, corner);
  return match ? list[match.index] : null;
}

/** Nearest item of the same kind as `place` that faces the same way. Both have `at` and `heading`. */
function nearest(items, place) {
  let best = null;
  items.forEach((item, index) => {
    if (item.kind !== place.kind) return;
    if (Math.abs(turnBetween(item.heading, place.heading)) > MATCH_TURN) return;
    const metres = distance(item.at, place.at);
    if (metres <= MATCH_DISTANCE && (!best || metres < best.metres)) best = { index, metres };
  });
  return best;
}

function sameApex(a, b) {
  return (
    a.kind === b.kind &&
    distance(a.at, b.at) <= SAME_APEX &&
    Math.abs(turnBetween(a.heading, b.heading)) <= MATCH_TURN
  );
}

/** Applies changes so the result still makes sense as a corner. */
function correct(corner, changes) {
  let { grade, shape, change, tightGrade, radius } = corner;

  if (changes.grade !== undefined || changes.shape !== undefined) {
    grade = changes.grade ?? grade;
    if (changes.shape !== undefined) shape = changes.shape;
    else if (grade > GENTLEST_SHAPE_GRADE) shape = null;

    if (shape) {
      if (changes.grade === undefined) grade = tightGrade;
      grade = Math.min(grade, GENTLEST_SHAPE_GRADE);
      change = null;
    } else if (change) {
      const sensible = change.kind === "tightens" ? change.grade < grade : change.grade > grade;
      if (!sensible) change = null;
    }
    tightGrade = change?.kind === "tightens" ? change.grade : grade;
    // Call timing uses the radius, so it has to agree with the grade.
    if (gradeForRadius(radius) !== tightGrade) {
      const tighter = tightGrade > 1 ? GRADE_RADII[tightGrade - 2] + 1 : 1;
      radius = clamp(radius, tighter, GRADE_RADII[tightGrade - 1]);
    }
  }

  return {
    ...corner,
    dir: changes.dir ?? corner.dir,
    grade,
    shape,
    change,
    tightGrade,
    radius,
    remark: changes.remark ?? null,
    muted: changes.muted ?? false,
    reviewed: true,
  };
}

/** Stored reviews may be old or damaged: keep only the ones that make sense. */
function usable(reviews) {
  if (!Array.isArray(reviews)) return [];
  const good = [];
  for (const review of reviews) {
    const at = review?.at;
    if (!Array.isArray(at) || !Number.isFinite(at[0]) || !Number.isFinite(at[1])) continue;
    if (!Number.isFinite(review.heading)) continue;
    try {
      good.push(makeReview(review, review.changes));
    } catch {
      // Not a valid review.
    }
  }
  return good;
}

function checkChanges(changes) {
  if (changes === null || typeof changes !== "object" || Array.isArray(changes)) {
    throw new Error("A review needs a set of changes.");
  }
  const checked = {};
  for (const [key, value] of Object.entries(changes)) {
    if (value === undefined) continue;
    checked[key] = checkChange(key, value);
  }
  return checked;
}

function checkChange(key, value) {
  switch (key) {
    case "dir":
      if (value !== "L" && value !== "R") throw new Error("Direction must be left or right.");
      return value;
    case "grade":
      if (!Number.isInteger(value) || value < 1 || value > 6) {
        throw new Error("Grade must be a whole number from 1 to 6.");
      }
      return value;
    case "shape":
      if (value !== null && value !== "hairpin" && value !== "square") {
        throw new Error("Shape must be hairpin, square or none.");
      }
      return value;
    case "muted":
      if (typeof value !== "boolean") throw new Error("Muted must be on or off.");
      return value;
    case "remark":
      return checkRemark(value);
    default:
      throw new Error(`A note has no "${key}" to change.`);
  }
}

function checkRemark(value) {
  if (value === null) return null;
  if (typeof value !== "string") throw new Error("A remark must be text.");
  const remark = value.trim();
  if (remark.length > MAX_REMARK) {
    throw new Error(`A remark can be at most ${MAX_REMARK} characters.`);
  }
  if (/[\u0000-\u001f\u007f-\u009f\u2028\u2029]/.test(remark)) {
    throw new Error("A remark must be a single line of plain text.");
  }
  return remark || null;
}
