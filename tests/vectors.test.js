import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { vectors } from "../scripts/vectors.js";

test("the engine still gives the recorded answers (if a change is intended: npm run vectors)", () => {
  const recorded = JSON.parse(readFileSync("spec/vectors.json", "utf8"));
  const current = JSON.parse(JSON.stringify(vectors()));
  assert.deepEqual(current.corners, recorded.corners);
  assert.deepEqual(current.legs, recorded.legs);
  assert.deepEqual(current.review, recorded.review);
  assert.deepEqual(current.crests, recorded.crests);
  assert.deepEqual(current.directions, recorded.directions);
  assert.deepEqual(current.turns, recorded.turns);
  assert.deepEqual(current.drives, recorded.drives);
});
