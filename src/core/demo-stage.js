import { travel } from "./geo.js";

const START = [-121.06, 39.22];
const START_HEADING = 20;
const ARC_SPACING = 9; // metres between drawn points in a bend

const straight = (metres) => ({ metres });
const left = (radius, degrees) => ({ radius, degrees: -degrees });
const right = (radius, degrees) => ({ radius, degrees });

// An invented mountain road.
const STAGE = [
  straight(190),
  right(170, 40), // easy opener
  straight(110),
  left(65, 65),
  straight(70),
  right(42, 65), // S-bend
  left(42, 75),
  right(60, 50),
  straight(280),
  left(14, 90), // square
  straight(130),
  right(13, 178), // hairpins, legs close together
  straight(120),
  left(12, 178),
  straight(130),
  right(14, 172),
  straight(100),
  left(115, 45), // tightens
  left(38, 65),
  straight(120),
  right(32, 65), // opens
  right(115, 45),
  straight(140),
  left(190, 80), // long sweeper
  straight(460), // flat out
  right(24, 80),
  straight(60),
  left(75, 55),
  right(100, 60),
  straight(150),
  right(45, 100),
  straight(90),
  left(30, 55), // S-bend
  right(30, 60),
  straight(260),
];

/** The built-in demo road, drawn the way maps draw roads. */
export function demoPoints() {
  let compass = START_HEADING;
  const points = [START];
  for (const { metres, radius, degrees } of STAGE) {
    if (metres) {
      points.push(travel(points.at(-1), compass, metres));
      continue;
    }
    const turn = Math.abs(degrees) * (Math.PI / 180);
    const pieces = Math.max(2, Math.round((radius * turn) / ARC_SPACING));
    const chord = 2 * radius * Math.sin(turn / pieces / 2);
    for (let i = 0; i < pieces; i += 1) {
      compass += degrees / pieces / 2;
      points.push(travel(points.at(-1), compass, chord));
      compass += degrees / pieces / 2;
    }
  }
  return points;
}
