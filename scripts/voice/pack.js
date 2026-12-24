// Cuts the readings into clips and packs them for the app. macOS only (afconvert):
// node scripts/voice/pack.js <folder of readings> ios/PaceNotes/Resources
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { clips } from "./clips.js";
import { EDGE, RATE, find, readWav, trim, writeWav } from "./sound.js";

const PAUSE = 0.08; // seconds after a clip that ends a phrase or stands before a comma
const APART = 0.08; // seconds between clips in the file, so that packing cannot smear one into the next
const PEAK = 0.9;

const [readings, app] = process.argv.slice(2);
const all = clips();
const sounds = new Map(all.map(({ key, text }) => [key, trim(readWav(join(readings, `${text}.wav`)))]));

let worst = { misfit: 0 };
const kept = all.filter((clip) => !clip.isRuler).map(({ key, from, until, runsOn }) => {
  const sound = sounds.get(key);
  const spot = (ruler) => {
    const found = find(sounds.get(ruler), sound);
    if (found.misfit > worst.misfit) worst = { ...found, key };
    return Math.round(found.at * RATE);
  };
  const part = sound.slice(from ? spot(from) : 0, until ? spot(until) : sound.length);
  const word = runsOn ? part : trim(part);
  // So that it does not click where it was cut.
  for (let i = 0; i < EDGE; i++) {
    word[i] *= i / EDGE;
    word[word.length - 1 - i] *= i / EDGE;
  }
  const cut = new Float32Array(word.length + (runsOn ? 0 : PAUSE * RATE));
  cut.set(word);
  return { key, cut };
});

const apart = Math.round(APART * RATE);
const whole = new Float32Array(kept.reduce((sum, { cut }) => sum + cut.length + apart, apart));
const loudest = kept.reduce((most, { cut }) => cut.reduce((a, value) => Math.max(a, Math.abs(value)), most), 0);
const list = {};
let at = apart;
for (const { key, cut } of kept) {
  whole.set(cut.map((value) => (value * PEAK) / loudest), at);
  list[key] = [at / RATE, cut.length / RATE].map((seconds) => Number(seconds.toFixed(4)));
  at += cut.length + apart;
}

const work = mkdtempSync(join(tmpdir(), "george-"));
const wav = join(work, "George.wav");
const m4a = join(app, "George.m4a");
writeWav(wav, whole);
execFileSync("afconvert", ["-f", "m4af", "-d", "aac", "-b", "32000", "-q", "127", "-s", "0", wav, m4a]);
rmSync(work, { recursive: true });
writeFileSync(join(app, "George.json"), `${JSON.stringify(list).replaceAll("],", "],\n")}\n`);
console.log(`${kept.length} clips, ${(at / RATE / 60).toFixed(1)} minutes; worst cut: ${JSON.stringify(worst)}`);
