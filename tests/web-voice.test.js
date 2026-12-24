import assert from "node:assert/strict";
import { afterEach, beforeEach, test } from "node:test";
import { Caller } from "../src/core/caller.js";
import { Voice } from "../src/services/voice.js";

/** A browser's voice: says one utterance after another. A stuck one never ends until it is cancelled. */
class FakeSynthesis {
  queue = [];
  heard = [];
  stuck = false;

  speak(utterance) {
    this.queue.push(utterance);
    if (this.queue.length === 1) this.start();
  }

  start() {
    if (this.queue.length && !this.stuck) this.heard.push(this.queue[0].text);
  }

  finish() {
    if (this.stuck || !this.queue.length) return;
    this.queue.shift().onend();
    this.start();
  }

  cancel() {
    this.stuck = false;
    const dropped = this.queue;
    this.queue = [];
    for (const utterance of dropped) utterance.onerror();
  }

  resume() {}
}

beforeEach(() => {
  globalThis.speechSynthesis = new FakeSynthesis();
  globalThis.SpeechSynthesisUtterance = class {
    constructor(text) {
      this.text = text;
    }
  };
});
afterEach(() => {
  delete globalThis.speechSynthesis;
  delete globalThis.SpeechSynthesisUtterance;
});

test("busy from the call until the phrase ends", () => {
  const voice = new Voice();
  voice.unlock();
  assert.equal(voice.busy, true);
  speechSynthesis.finish();
  assert.equal(voice.busy, false);
  voice.say("left 4");
  assert.equal(voice.busy, true);
  speechSynthesis.finish();
  assert.equal(voice.busy, false);
  assert.deepEqual(speechSynthesis.heard, [" ", "left 4"]);
});

test("turned off it says nothing, and a browser without speech is quietly put up with", () => {
  const voice = new Voice();
  voice.enabled = false;
  voice.say("left 4");
  assert.deepEqual(speechSynthesis.heard, []);
  delete globalThis.speechSynthesis;
  const mute = new Voice();
  mute.unlock();
  mute.say("left 4");
  mute.stop();
  assert.equal(mute.busy, false);
});

test("a voice that gets stuck, even before the first note, is heard again", () => {
  const corners = [300, 600, 900, 1200].map((entry, i) => ({
    id: `c${i}`, dir: "L", grade: i + 3, tightGrade: i + 3, shape: null, change: null, long: false, radius: 60,
    entry, apex: entry + 10, exit: entry + 20, muted: false, remark: null, crest: null,
  }));
  const caller = new Caller(corners, "numeric");
  const voice = new Voice();
  speechSynthesis.stuck = true;
  voice.unlock();
  for (let tick = 0; tick < 700; tick += 1) {
    const time = tick / 10;
    const say = caller.step({ s: time * 20, speed: 20, time, busy: voice.busy });
    if (say) voice.say(say.text);
    if (say?.text === "left 4") speechSynthesis.stuck = true; // in the middle of it
    if (tick % 10 === 0) speechSynthesis.finish();
  }
  assert.deepEqual(speechSynthesis.heard, ["left 3", "left 4", "left 5", "left 6"]);
});
