// Has George read whatever has not been read yet:
// node scripts/voice/record.js <folder for the readings> <node_modules with kokoro-js> <folder of the Kokoro model>
// He is the voice bm_george of Kokoro-82M (Apache 2.0). About five minutes; it can be stopped and started again.
import { existsSync, mkdirSync } from "node:fs";
import { basename, dirname, join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { clips } from "./clips.js";

const SPEED = 1.15;

const [out, modules, model] = process.argv.slice(2).map((path) => resolve(path));
const load = (file) => import(pathToFileURL(join(modules, file)).href);
const { env } = await load("@huggingface/transformers/dist/transformers.node.mjs");
env.allowRemoteModels = false;
env.localModelPath = dirname(model);
const { KokoroTTS } = await load("kokoro-js/dist/kokoro.js");
const george = await KokoroTTS.from_pretrained(basename(model), { dtype: "fp32", device: "cpu" });

mkdirSync(out, { recursive: true });
for (const text of new Set(clips().map((clip) => clip.text))) {
  const file = join(out, `${text}.wav`);
  if (existsSync(file)) continue;
  await (await george.generate(text, { voice: "bm_george", speed: SPEED })).save(file);
  console.log(text);
}
