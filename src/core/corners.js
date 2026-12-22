import { deg, offset, rad, turnBetween } from "./geo.js";
import { pointAt } from "./path.js";

/**
 * Corner detection.
 *
 * Map geometry is a simplified drawing of the road: straights are often two
 * points hundreds of metres apart, bends a handful of points. So point spacing
 * says nothing about whether a corner is real, and nothing here discards one
 * for being sparsely drawn.
 *
 *  1. Each vertex turns the road by a known angle. Spread that angle over the
 *     stretch of road the vertex stands for. Summed, this is heading along the
 *     road, and total turn is conserved.
 *  2. Describe the road with as few arcs as stay within a few metres of it.
 *     Drawing noise moves the road less than that, so it does not earn an arc.
 *  3. Consecutive arcs that bend the same way are one corner. If one arc would
 *     do for the whole corner, near enough, it has one grade. Otherwise the
 *     grades of its arcs say whether it tightens or opens.
 */

const JITTER = 0.3; // metres of sideways wobble dropped outright
const DRAWING_ERROR = 2; // metres a drawn vertex may stray from the real road
const SPILL = 0.35; // how far a turn may reach one way, as a share of the gap the other way
const STEP = 2; // metres between heading samples
const SMOOTHING = 14; // metres
const ARC_ERROR = 3; // metres an arc may stray before it is split in two
const ARC_DRIFT = 0.01; // plus this per metre of arc, as heading noise adds up
const SWERVE_ERROR = 5; // the same for a slight swerve that ends heading as it began: a lane shift...
const SHARP_SWERVE_ERROR = 2; // ...and for a sharp one: a staggered junction, a small roundabout
const SAME_HEADING = 10; // degrees between its ends that still make it a swerve
const SHARP = 17; // degrees off that heading that make it sharp
const CHANGE_ERROR = 2; // times that before a corner counts as changing radius
const CHANGE_RATIO = 1.7; // and how much the radius must differ to be worth saying
const BENDING = 1 / 400; // curvature above which the road counts as turning
const VALLEY = 0.6; // an arc with less than this share of both neighbours' curvature separates them
const MIN_ARC = 10; // metres, the shortest arc a radius is measured over
const MIN_ANGLE = 14; // degrees in a corner
const MIN_PART = 12; // degrees in a part of a corner that gets its own grade
const LONG = 90; // metres
const END_SHIFT = 3; // metres; a turn that moves the route less than this before it ends is noise
const ABOUT_TURN = 175; // degrees at one vertex
const DOUBLED_BACK = 1; // metres between the legs of a U-turn on the spot

/** Upper radius in metres for grades 1 (tightest) to 6 (gentlest). */
export const GRADE_RADII = [20, 32, 50, 80, 130, 260];

export function gradeForRadius(radius) {
  const index = GRADE_RADII.findIndex((limit) => radius <= limit);
  return index < 0 ? null : index + 1;
}

export function findCorners(path) {
  const curvature = smooth(curvatureAlong(path), Math.round(SMOOTHING / STEP));
  const headings = prefixSums(curvature).map((sum) => sum * STEP);
  return bends(fitArcs(headings), headings)
    .map((arcs) => {
      const turn = arcs.reduce((sum, arc) => sum + arc.turn, 0);
      const parts = partsOf(arcs, headings).map((arc) => sharpen(arc, curvature));
      return describeBend(path, turn, parts);
    })
    .filter((corner) => corner && !isLooseEnd(path, corner))
    .map((corner, i) => ({ id: `c${i + 1}`, ...corner }));
}

/** A turn so near either end of the route that hardly any road goes the new way. */
function isLooseEnd(path, { apex, angle }) {
  const leg = Math.min(apex, path.length - apex);
  return leg * Math.sin(rad(Math.min(angle, 90))) < END_SHIFT;
}

/** Curvature in radians per metre, right positive, for each STEP of the road. */
function curvatureAlong(path) {
  const cells = new Float64Array(Math.ceil(path.length / STEP) + 1);
  const keep = simplify(path);

  for (let k = 1; k < keep.length - 1; k += 1) {
    const [i, j, l] = [keep[k - 1], keep[k], keep[k + 1]];
    const before = path.s[j] - path.s[i];
    const after = path.s[l] - path.s[j];
    const turn = rad(
      turnBetween(chordHeading(path, i, j), chordHeading(path, j, l)),
    );
    if (Math.abs(turn) < 1e-6) continue;
    // Turning round on the spot is not a bend, and could be to either side.
    const doubledBack = Math.min(before, after) * Math.sin(Math.abs(turn)) < DOUBLED_BACK;
    if (Math.abs(turn) > rad(ABOUT_TURN) && doubledBack) continue;

    // A rounded corner strays reach * tan(turn / 4) from its drawn vertex. If
    // the drawing is accurate, that bounds how gradual the turn can be.
    const reach = DRAWING_ERROR / Math.tan(Math.abs(turn) / 4);
    const from = path.s[j] - Math.max(1, Math.min(before / 2, after * SPILL, reach));
    const to = path.s[j] + Math.max(1, Math.min(after / 2, before * SPILL, reach));
    const density = turn / (to - from);
    for (
      let cell = Math.max(0, Math.floor(from / STEP));
      cell <= Math.min(cells.length - 1, Math.floor(to / STEP));
      cell += 1
    ) {
      const overlap = Math.min(to, (cell + 1) * STEP) - Math.max(from, cell * STEP);
      if (overlap > 0) cells[cell] += (density * overlap) / STEP;
    }
  }
  return cells;
}

function chordHeading(path, i, j) {
  const { x, y } = offset(path.points[i], path.points[j]);
  return (Math.atan2(x, y) * 180) / Math.PI;
}

/** Douglas-Peucker. Returns the indices of the points worth keeping. */
function simplify(path) {
  const { points } = path;
  const keep = new Set([0, points.length - 1]);
  const stack = [[0, points.length - 1]];
  while (stack.length) {
    const [from, to] = stack.pop();
    const end = offset(points[from], points[to]);
    const chord = Math.hypot(end.x, end.y);
    let worst = JITTER;
    let split = -1;
    for (let i = from + 1; i < to; i += 1) {
      const p = offset(points[from], points[i]);
      const along = chord ? (p.x * end.x + p.y * end.y) / chord : 0;
      const error =
        along <= 0
          ? Math.hypot(p.x, p.y)
          : along >= chord
            ? Math.hypot(p.x - end.x, p.y - end.y)
            : Math.abs(p.x * end.y - p.y * end.x) / chord;
      if (error > worst) {
        worst = error;
        split = i;
      }
    }
    if (split > 0) {
      keep.add(split);
      stack.push([from, split], [split, to]);
    }
  }
  return [...keep].sort((a, b) => a - b);
}

/** Centred moving average that treats the road beyond either end as straight. */
function smooth(values, width) {
  const half = width >> 1;
  const sums = prefixSums(values);
  return Float64Array.from(values, (_, i) => {
    const from = Math.max(0, i - half);
    const to = Math.min(values.length, i + half + 1);
    return (sums[to] - sums[from]) / (2 * half + 1);
  });
}

function prefixSums(values) {
  const sums = new Float64Array(values.length + 1);
  for (let i = 0; i < values.length; i += 1) sums[i + 1] = sums[i] + values[i];
  return sums;
}

/**
 * The road as touching arcs, { from, to, turn }: sample indices and radians.
 * Splits like Douglas-Peucker, but on heading against distance, where an arc is
 * a straight line.
 */
function fitArcs(headings) {
  const knots = [0];
  const ahead = [headings.length - 1];
  while (ahead.length) {
    const { error, split } = compareToArc(headings, knots.at(-1), ahead.at(-1));
    if (error > 1 && split > 0) ahead.push(split);
    else knots.push(ahead.pop());
  }
  // A split can turn out needless once its neighbours are in place.
  const kept = [0];
  for (let i = 1; i < knots.length - 1; i += 1) {
    if (compareToArc(headings, kept.at(-1), knots[i + 1]).error > 1) kept.push(knots[i]);
  }
  kept.push(knots.at(-1));
  return kept.slice(1).map((to, i) => arcBetween(headings, kept[i], to));
}

const arcBetween = (headings, from, to) => ({ from, to, turn: headings[to] - headings[from] });
const curvatureOf = (arc) => arc.turn / (arc.to - arc.from) / STEP;
const degreesIn = (arc) => Math.abs(deg(arc.turn));

/**
 * How far sideways one arc would move this stretch of road, as a multiple of
 * what is allowed there, and the sample where its heading is most wrong.
 */
function compareToArc(headings, from, to) {
  const perSample = (headings[to] - headings[from]) / (to - from);
  let sideways = 0;
  let furthest = 0;
  let worst = 0;
  let split = -1;
  for (let i = from + 1; i < to; i += 1) {
    const wrong = headings[i] - headings[from] - perSample * (i - from);
    sideways += wrong * STEP;
    furthest = Math.max(furthest, Math.abs(sideways));
    if (Math.abs(wrong) > worst) {
      worst = Math.abs(wrong);
      split = i;
    }
  }
  const isSwerve = Math.abs(headings[to] - headings[from]) < rad(SAME_HEADING);
  const swerveError = worst > rad(SHARP) ? SHARP_SWERVE_ERROR : SWERVE_ERROR;
  const allowed = (isSwerve ? swerveError : ARC_ERROR) + ARC_DRIFT * (to - from) * STEP;
  return { error: furthest / allowed, split };
}

/** Groups of consecutive arcs that bend the same way. */
function bends(arcs, headings) {
  const found = [];
  let previous = 0;
  arcs.forEach((arc, i) => {
    const curvature = curvatureOf(arc);
    const side = Math.abs(curvature) < BENDING ? 0 : Math.sign(curvature);
    // Two corners stay two if the road clearly straightens between them, even
    // when what is left of the straight still bends a little. But a flat spot in
    // a bend that one arc fits is only the drawing.
    const [before, after] = [arcs[i - 1], arcs[i + 1]];
    const isFlatter = [before, after].every(
      (next) =>
        next &&
        degreesIn(next) >= MIN_ANGLE &&
        Math.abs(curvature) < VALLEY * side * curvatureOf(next),
    );
    const isValley = isFlatter && compareToArc(headings, before.from, after.to).error > 1;
    if (side && !isValley) {
      if (side === previous) found.at(-1).push(arc);
      else found.push([arc]);
    }
    previous = isValley ? 0 : side;
  });
  return found;
}

/** The arcs of a bend that matter: without slight ends, and one if one will do. */
function partsOf(arcs, headings) {
  const first = arcs.findIndex((arc) => degreesIn(arc) >= MIN_PART);
  const last = arcs.findLastIndex((arc) => degreesIn(arc) >= MIN_PART);
  const parts = first < 0 ? arcs : arcs.slice(first, last + 1);
  const [from, to] = [parts[0].from, parts.at(-1).to];
  const oneWillDo = first < 0 || compareToArc(headings, from, to).error <= CHANGE_ERROR;
  return oneWillDo ? [arcBetween(headings, from, to)] : parts;
}

/**
 * The same arc measured in metres, with its ends where the turning really is.
 * Smoothing and sparse vertices smear a turn into the straights beside it, but
 * it keeps its centre, and its spread: an even arc of length L has a variance
 * of L^2 / 12, and smoothing adds its own.
 */
function sharpen({ from, to, turn }, curvature) {
  let weight = 0;
  let first = 0;
  let second = 0;
  for (let i = from; i < to; i += 1) {
    const share = Math.max(0, curvature[i] * Math.sign(turn));
    const s = (i + 0.5 - from) * STEP;
    weight += share;
    first += share * s;
    second += share * s * s;
  }
  const centre = first / weight;
  const variance = second / weight - centre * centre;
  const length = Math.sqrt(Math.max(MIN_ARC ** 2, 12 * variance - SMOOTHING ** 2));
  return {
    from: from * STEP + Math.max(0, centre - length / 2),
    to: from * STEP + Math.min((to - from) * STEP, centre + length / 2),
    turn,
  };
}

/** `turn` is the whole bend's, in radians. `parts` are its arcs, in metres. */
function describeBend(path, turn, parts) {
  const angle = Math.abs(deg(turn));
  if (angle < MIN_ANGLE) return null;

  // Slight parts inside a corner do not get a say in its grade.
  const radiusOf = (arc) => (arc.to - arc.from) / Math.abs(arc.turn);
  const graded = parts.filter((arc) => degreesIn(arc) >= MIN_PART);
  const tightest = graded.reduce((a, b) => (radiusOf(b) < radiusOf(a) ? b : a));
  const radius = radiusOf(tightest);
  const tightGrade = gradeForRadius(radius);
  if (!tightGrade) return null;

  const entry = parts[0].from;
  const exit = Math.min(path.length, parts.at(-1).to);
  const length = exit - entry;
  const apex = (tightest.from + tightest.to) / 2;

  // A shape has to be tight all the way round, not just somewhere.
  const average = length / parts.reduce((sum, arc) => sum + Math.abs(arc.turn), 0);
  let shape = null;
  if (angle >= 140 && angle <= 230 && radius <= 32 && average <= 40) shape = "hairpin";
  else if (angle >= 75 && angle <= 105 && radius <= 25 && average <= 32) shape = "square";

  let grade = tightGrade;
  let change = null;
  if (!shape) {
    const first = radiusOf(graded[0]);
    const last = radiusOf(graded.at(-1));
    const firstGrade = gradeForRadius(first) ?? 6;
    const lastGrade = gradeForRadius(last) ?? 6;
    if (firstGrade > tightGrade && first > CHANGE_RATIO * radius) {
      grade = firstGrade;
      change = { kind: "tightens", grade: tightGrade };
    } else if (lastGrade > tightGrade && last > CHANGE_RATIO * radius) {
      change = { kind: "opens", grade: lastGrade };
    }
  }

  const at = pointAt(path, apex);
  return {
    dir: turn > 0 ? "R" : "L",
    grade,
    tightGrade,
    shape,
    change,
    long: length >= LONG,
    angle: Math.round(angle),
    radius: Math.round(radius),
    entry: Math.round(entry),
    apex: Math.round(apex),
    exit: Math.round(exit),
    at: at.point,
    heading: Math.round(at.heading),
  };
}
