import assert from "node:assert/strict";
import { test } from "node:test";
import { deg, travel, turnBetween } from "../src/core/geo.js";
import { buildPath, pointAt } from "../src/core/path.js";
import { findCorners, gradeForRadius, GRADE_RADII } from "../src/core/corners.js";
import { arc, messyPoints, randomFrom, road, roadPoints } from "./road.js";

const SPACINGS = [2, 3, 5, 8, 10, 15, 22];
const SEEDS = [1, 2, 3, 4, 5, 6, 7, 8];

const cornersOf = (segments, options) => findCorners(road(segments, options));

/** Run a check over every vertex spacing, and over jittered copies if asked. */
function everyDrawing(segments, check, { spacings = SPACINGS, jitter = 0 } = {}) {
  for (const spacing of spacings) {
    for (const straightSpacing of [Infinity, 12]) {
      for (const seed of jitter ? SEEDS : [1]) {
        const options = { spacing, straightSpacing, jitter, seed };
        check(cornersOf(segments, options), JSON.stringify(options));
      }
    }
  }
}

const BENDS = [
  [12, 180, "hairpin"],
  [20, 180, "hairpin"],
  [15, 90, "square"],
  [25, 60, null],
  [40, 70, null],
  [60, 80, null],
  [60, 120, null],
  [100, 60, null],
  [150, 90, null],
  [200, 40, null],
];

test("grades follow the radius table", () => {
  GRADE_RADII.forEach((limit, i) => {
    assert.equal(gradeForRadius(limit), i + 1);
    assert.equal(gradeForRadius(limit + 0.1), i + 2 > 6 ? null : i + 2);
  });
});

for (const [radius, angle, shape] of BENDS) {
  test(`R${radius} ${angle} degrees reads the same however it is drawn`, () => {
    for (const straight of [15, 150, 600]) {
      const bend = arc(radius, angle);
      everyDrawing([[straight], bend, [straight]], (corners, drawing) => {
        assert.equal(corners.length, 1, drawing);
        const [corner] = corners;
        assert.equal(corner.dir, "R", drawing);
        assert.equal(corner.shape, shape, drawing);
        assert.equal(corner.change, null, drawing);
        assert.equal(corner.grade, corner.tightGrade, drawing);
        assert.ok(Math.abs(corner.tightGrade - gradeForRadius(radius)) <= 1, drawing);
        assert.ok(Math.abs(corner.angle - angle) <= 8, `${drawing} turned ${corner.angle}`);
        assert.ok(Math.abs(corner.entry - straight) <= 20, `${drawing} entry ${corner.entry}`);
        assert.ok(Math.abs(corner.exit - straight - bend[0]) <= 20, `${drawing} exit ${corner.exit}`);
        // Clear of the threshold, `long` does not depend on the drawing.
        if (Math.abs(bend[0] - 90) > 12) assert.equal(corner.long, bend[0] > 90, drawing);
      });
    }
  });
}

test("radius is accurate when a bend has enough vertices to define it", () => {
  for (const [radius, angle] of BENDS.filter(([r]) => r >= 40)) {
    everyDrawing(
      [[150], arc(radius, angle), [150]],
      ([corner], drawing) => {
        assert.ok(Math.abs(corner.radius / radius - 1) < 0.12, `${drawing} R${radius}: ${corner.radius}`);
      },
      { spacings: [2, 3, 5, 8, 10] },
    );
  }
});

test("moderate jitter neither loses, splits nor misgrades a bend", () => {
  for (const [radius, angle] of BENDS) {
    let total = 0;
    let wrong = 0;
    everyDrawing(
      [[150], arc(radius, angle), [150]],
      (corners) => {
        total += 1;
        const off = Math.abs(corners[0]?.tightGrade - gradeForRadius(radius));
        if (corners.length !== 1 || corners[0].change || !(off <= 1)) wrong += 1;
      },
      { jitter: 0.5 },
    );
    assert.ok(wrong <= total * 0.03, `R${radius} ${angle}: ${wrong} of ${total} wrong`);
  }
});

test("heavy jitter mostly leaves bends whole", () => {
  for (const [radius, angle] of BENDS) {
    let total = 0;
    let wrong = 0;
    everyDrawing(
      [[150], arc(radius, angle), [150]],
      (corners) => {
        total += 1;
        if (corners.length !== 1) wrong += 1;
      },
      { jitter: 0.8 },
    );
    assert.ok(wrong <= total * 0.12, `R${radius} ${angle}: ${wrong} of ${total} wrong`);
  }
});

test("a junction drawn as a single vertex is a square", () => {
  const start = [-121.06, 39.22];
  for (const leg of [20, 60, 400]) {
    const [, corner] = roadPoints([[leg]], { start });
    const [, end] = roadPoints([[leg]], { start: corner, heading: 270 });
    const corners = findCorners(buildPath([start, corner, end]));
    assert.equal(corners.length, 1);
    assert.equal(corners[0].shape, "square");
    assert.equal(corners[0].dir, "L");
    assert.ok(Math.abs(corners[0].angle - 90) <= 3);
    assert.ok(Math.abs(corners[0].apex - leg) <= 2);
  }
});

test("S-bends are two corners", () => {
  for (const gap of [[], [[8]], [[40]]]) {
    for (const jitter of [0, 0.5]) {
      everyDrawing(
        [[70], arc(35, 80), ...gap, arc(35, -80), [70]],
        (corners, drawing) => assert.equal(corners.map((c) => c.dir).join(""), "RL", drawing),
        { jitter },
      );
    }
  }
});

test("same-direction corners 30 m apart stay two", () => {
  for (const [a, b] of [
    [arc(35, 80), arc(55, 50)],
    [arc(60, 60), arc(60, 60)],
    [arc(15, 90), arc(15, 90)],
  ]) {
    everyDrawing([[80], a, [30], b, [80]], (corners, drawing) => {
      assert.equal(corners.map((c) => c.dir).join(""), "RR", drawing);
    });
  }
});

test("a bend that tightens says the entry grade, then the tighter one", () => {
  for (const parts of [
    [arc(60, 100), arc(30, 40)],
    [arc(100, 50), arc(40, 60)],
  ]) {
    everyDrawing([[150], ...parts, [150]], (corners, drawing) => {
      assert.equal(corners.length, 1, drawing);
      const [{ grade, tightGrade, change }] = corners;
      assert.equal(change?.kind, "tightens", drawing);
      assert.equal(change.grade, tightGrade, drawing);
      assert.ok(grade > change.grade, drawing);
    });
  }
});

test("a bend that opens says the tight grade, then the gentler one", () => {
  for (const parts of [
    [arc(30, 40), arc(60, 100)],
    [arc(25, 70), arc(70, 50)],
  ]) {
    everyDrawing([[150], ...parts, [150]], (corners, drawing) => {
      assert.equal(corners.length, 1, drawing);
      const [{ grade, tightGrade, change }] = corners;
      assert.equal(change?.kind, "opens", drawing);
      assert.equal(grade, tightGrade, drawing);
      assert.ok(change.grade > grade, drawing);
    });
  }
});

test("straights and gentle bends are silent", () => {
  everyDrawing([[1500]], (corners) => assert.deepEqual(corners, []), { jitter: 0.8 });
  for (const radius of [420, 600, 1500]) {
    everyDrawing([[100], arc(radius, 40), [100]], (corners, drawing) => {
      assert.deepEqual(corners, [], drawing);
    });
  }
  assert.deepEqual(findCorners(buildPath([[0, 50], [0, 50.00002]])), []);
});

/** Straight on for `ahead` metres after a turn of `degrees` drawn as one vertex. */
function kinked(...pieces) {
  const points = [[-121.06, 39.22]];
  let heading = 0;
  for (const [ahead, degrees = 0] of pieces) {
    heading += degrees;
    points.push(travel(points.at(-1), heading, ahead));
  }
  return points;
}
const dirs = (points) => findCorners(buildPath(points)).map((c) => c.dir).join("");

test("lane shifts are silent, staggered junctions are not", () => {
  for (const [shift, over] of [[2, 5], [2.5, 15], [3.5, 10], [3.5, 40], [5, 25]]) {
    const angle = deg(Math.atan2(shift, over));
    const slope = Math.hypot(shift, over);
    assert.equal(dirs(kinked([250], [slope, angle], [250, -angle])), "", `${shift} over ${over}`);
  }
  for (const gap of [8, 12, 25]) {
    assert.equal(dirs(kinked([200], [gap, 90], [200, -90])), "RL", `${gap} m apart`);
  }
});

test("a crooked last point does not invent a corner", () => {
  for (const degrees of [30, 60, 90]) {
    assert.equal(dirs(kinked([400], [2.5, degrees])), "");
  }
  assert.equal(dirs(kinked([400], [8, 90])), "R"); // a real turning just before the end
});

test("turning round on the spot is not called as a bend to one side", () => {
  assert.equal(dirs(kinked([300], [300, 180])), "");
  assert.equal(dirs(kinked([300], [300, 165])), "R"); // a sharp junction is
});

test("a long bend with a flat spot is one corner", () => {
  const flat = [[150], arc(100, 80), [12], arc(100, 90), [150]];
  everyDrawing(flat, (corners, drawing) => assert.equal(corners.length, 1, drawing));
});

test("a slight change of radius is not worth a word", () => {
  everyDrawing([[150], arc(55, 70), arc(45, 70), [150]], (corners, drawing) => {
    assert.equal(corners.length, 1, drawing);
    assert.equal(corners[0].change, null, drawing);
  });
});

test("carelessly drawn roads keep their corners and gain none", () => {
  const segments = [
    [200], arc(15, 90), [120], arc(12, -180), [150], arc(40, 70), [100], arc(70, -80), [300],
    arc(25, 60), arc(25, -60), [200],
  ];
  for (const decimals of [5, 6]) {
    let wrong = 0;
    for (const spacing of [2, 4, 8]) {
      for (let seed = 1; seed <= 25; seed += 1) {
        for (const straightSpacing of [Infinity, 20]) {
          const drawn = messyPoints(segments, { spacing, straightSpacing, decimals, seed });
          if (dirs(drawn) !== "RLRLRL") wrong += 1;
        }
      }
    }
    assert.ok(wrong <= 1, `${wrong} of 150 wrong at ${decimals} decimals`);
  }
});

const STAGE = [
  [120], arc(40, 70), [60], arc(15, -90), [200], arc(100, 50), arc(40, 60), [90],
  arc(12, -180), [50], arc(150, 60), [25], arc(30, -75), [140],
];
const without = (corner, ...names) =>
  Object.fromEntries(Object.entries(corner).filter(([name]) => !names.includes(name)));

test("a mirrored road gives mirrored corners", () => {
  const mirrored = STAGE.map(([length, radius]) => (radius ? [length, -radius] : [length]));
  for (const spacing of SPACINGS) {
    const right = cornersOf(STAGE, { spacing });
    const left = cornersOf(mirrored, { spacing });
    assert.ok(right.length >= 6);
    const plain = (corner) => without(corner, "dir", "at", "heading");
    assert.deepEqual(left.map(plain), right.map(plain));
    left.forEach((corner, i) => assert.notEqual(corner.dir, right[i].dir));
  }
});

test("driving the other way flips direction and swaps tightens with opens", () => {
  const flipped = { tightens: "opens", opens: "tightens" };
  for (const spacing of SPACINGS) {
    const path = road(STAGE, { spacing });
    const out = findCorners(path);
    const back = findCorners(buildPath([...path.points].reverse())).reverse();
    assert.equal(back.length, out.length);
    assert.ok(out.some((corner) => corner.change));
    out.forEach((corner, i) => {
      assert.notEqual(back[i].dir, corner.dir);
      assert.equal(back[i].shape, corner.shape);
      assert.equal(back[i].change?.kind, flipped[corner.change?.kind]);
      assert.ok(Math.abs(back[i].tightGrade - corner.tightGrade) <= 1);
      assert.ok(Math.abs(path.length - back[i].exit - corner.entry) <= 10);
    });
  }
});

/** A long random road, about `length` metres. */
function wander(length, options) {
  const random = randomFrom(5);
  const segments = [];
  for (let total = 0; total < length; ) {
    const side = random() < 0.5 ? -1 : 1;
    const pair = [[20 + random() * 150], arc(15 + random() * 150, side * (20 + random() * 100))];
    segments.push(...pair);
    total += pair[0][0] + pair[1][0];
  }
  return road(segments, options);
}

test("corners are ordered, apart, and exactly the shape the contract gives", () => {
  for (const jitter of [0, 0.8]) {
    const path = wander(20_000, { jitter });
    const corners = findCorners(path);
    assert.ok(corners.length > 50);
    corners.forEach((corner, i) => {
      assert.deepEqual(
        Object.keys(corner).sort(),
        ["angle", "apex", "at", "change", "dir", "entry", "exit", "grade", "heading", "id",
          "long", "radius", "shape", "tightGrade"],
      );
      assert.equal(corner.id, `c${i + 1}`);
      assert.ok(corner.entry >= (corners[i - 1]?.exit ?? 0));
      assert.ok(corner.entry < corner.apex && corner.apex < corner.exit);
      assert.ok(corner.exit <= Math.ceil(path.length));
      assert.ok(corner.grade >= 1 && corner.grade <= 6);
      if (corner.change) assert.notEqual(corner.change.grade, corner.grade);
      const apex = pointAt(path, corner.apex);
      assert.ok(Math.abs(turnBetween(apex.heading, corner.heading)) < 90);
      assert.equal(corner.at.length, 2);
    });
  }
});

test("a 200 km route with 40,000 points takes well under a second", () => {
  const path = wander(200_000, { spacing: 5, straightSpacing: 5, jitter: 0.5 });
  assert.ok(path.points.length > 38_000);
  const start = performance.now();
  findCorners(path);
  assert.ok(performance.now() - start < 800);
});
