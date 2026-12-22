import test from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { shellFiles } from "../scripts/shell.js";

test("the offline file list is current (run: npm run shell)", () => {
  assert.deepEqual(JSON.parse(readFileSync("shell.json", "utf8")), shellFiles());
});

test("core stays portable: no platform, clock or randomness", () => {
  for (const file of readdirSync("src/core")) {
    const code = readFileSync(`src/core/${file}`, "utf8").replace(/\/\*[\s\S]*?\*\/|\/\/.*/g, "");
    assert.doesNotMatch(
      code,
      /\b(document|window|navigator|localStorage|fetch|performance|setTimeout|setInterval|Date|Math\.random)\b/,
      file,
    );
    for (const [, from] of code.matchAll(/from\s+"([^"]+)"/g)) {
      assert.match(from, /^\.\/[\w-]+\.js$/, `${file} imports ${from}`);
    }
  }
});
