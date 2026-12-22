import { offset, rad } from "../core/geo.js";
import { noteFor } from "../core/notes.js";
import { pointAt, slice } from "../core/path.js";
import { svg } from "./dom.js";

/** Tightest to gentlest. Red to blue rather than red to green, and always shown with the number. */
export const GRADE_COLORS = [null, "#ff5247", "#ff8f3a", "#ffce3d", "#ecf3bd", "#93d7f2", "#5f9ff2"];

/** The word that replaces the number for corners the co-driver calls by shape. */
export const shapeWord = (corner) =>
  corner.shape === "hairpin" ? "Hairpin" : corner.shape === "square" ? "Square" : null;

/** What to write where the grade goes: "3", "5\u203a3" when it tightens, or the shape. */
export const gradeMark = (corner) =>
  shapeWord(corner) ??
  (corner.change?.kind === "tightens" ? `${corner.grade}\u203a${corner.change.grade}` : String(corner.grade));

/** The note as spoken, as a written line. */
export function noteLine(corner, wording) {
  const note = noteFor(corner, wording);
  return note[0].toUpperCase() + note.slice(1);
}

/** The road as the map draws it, turned so you arrive from below. */
export function roadDrawing(path, corner) {
  const from = Math.max(0, corner.entry - 30);
  const points = slice(path, from, Math.min(path.length, corner.exit + 30));
  const up = rad(pointAt(path, corner.entry - 5).heading);
  const metres = points.map((point) => {
    const { x, y } = offset(points[0], point);
    return [x * Math.cos(up) - y * Math.sin(up), -(x * Math.sin(up) + y * Math.cos(up))];
  });
  return drawing(metres, "tulip");
}

/**
 * A roadbook "tulip": start at the ball, leave by the arrow. Drawn from the
 * corner itself, so a hairpin looks like a hairpin.
 */
export function tulip(corner) {
  return drawing(tulipPoints(corner), "tulip");
}

function tulipPoints({ dir, angle, shape, grade, long }) {
  const degrees =
    shape === "hairpin"
      ? Math.min(205, Math.max(165, angle))
      : shape === "square"
        ? 90
        : Math.min(215, Math.max(22, angle));
  const turn = (degrees * Math.PI) / 180;
  const radius = shape === "square" ? 5 : shape === "hairpin" ? 15 : 12 + grade * 6 + (long ? 10 : 0);
  const side = dir === "L" ? -1 : 1;
  const leadIn = 42;
  const leadOut = shape === "hairpin" ? 40 : 44;
  const points = [[0, leadIn]];
  const steps = Math.max(6, Math.ceil(degrees / 6));
  for (let i = 0; i <= steps; i += 1) {
    const t = (turn * i) / steps;
    points.push([side * radius * (1 - Math.cos(t)), -radius * Math.sin(t)]);
  }
  const [x, y] = points.at(-1);
  points.push([x + side * Math.sin(turn) * leadOut, y - Math.cos(turn) * leadOut]);
  return points;
}

/** Fits points into a square, with a ball at the start and an arrowhead at the end. */
function drawing(points, className) {
  const size = 100;
  const margin = 17;
  const xs = points.map((p) => p[0]);
  const ys = points.map((p) => p[1]);
  const [left, right, top, bottom] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
  const scale = (size - margin * 2) / Math.max(right - left, bottom - top, 1);
  const fit = points.map(([x, y]) => [
    size / 2 + (x - (left + right) / 2) * scale,
    size / 2 + (y - (top + bottom) / 2) * scale,
  ]);
  const end = fit.at(-1);
  const before = fit.findLast((p) => Math.hypot(p[0] - end[0], p[1] - end[1]) > 6) ?? fit[0];
  const angle = Math.atan2(end[1] - before[1], end[0] - before[0]);
  const at = (forward, across) =>
    [
      end[0] + Math.cos(angle) * forward - Math.sin(angle) * across,
      end[1] + Math.sin(angle) * forward + Math.cos(angle) * across,
    ]
      .map((n) => n.toFixed(1))
      .join(" ");
  const line = [...fit.slice(0, -1), [end[0] - Math.cos(angle) * 6, end[1] - Math.sin(angle) * 6]];
  return svg(
    `svg.${className}`,
    { viewBox: `0 0 ${size} ${size}`, "aria-hidden": "true", focusable: "false" },
    svg("path", {
      d: `M${line.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join("L")}`,
      fill: "none",
      stroke: "currentColor",
      "stroke-width": 11,
      "stroke-linejoin": "round",
    }),
    svg("circle", { cx: fit[0][0].toFixed(1), cy: fit[0][1].toFixed(1), r: 9, fill: "currentColor" }),
    svg("path", { d: `M${at(12, 0)}L${at(-10, 16)}L${at(-10, -16)}Z`, fill: "currentColor" }),
  );
}

/**
 * The route laid out straight, one tick per corner: taller and redder is
 * tighter. Lets two routes be compared at a glance.
 */
export function stageStrip(route) {
  const height = 28;
  const strip = svg("svg.strip", {
    viewBox: `0 0 1000 ${height}`,
    preserveAspectRatio: "none",
    "aria-hidden": "true",
  });
  for (let grade = 6; grade >= 1; grade -= 1) {
    const d = route.corners
      .filter((corner) => corner.tightGrade === grade && !corner.muted)
      .map((corner) => {
        const x = ((corner.apex / route.path.length) * 1000).toFixed(1);
        return `M${x} ${height}V${height - (8 - grade) * 3.6}`;
      })
      .join("");
    if (d) {
      strip.append(
        svg("path", { d, stroke: GRADE_COLORS[grade], "stroke-width": 2.5, "vector-effect": "non-scaling-stroke" }),
      );
    }
  }
  return strip;
}
