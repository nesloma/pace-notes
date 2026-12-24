// The little sound work the clips need: WAV files, trimming, and finding where one reading starts within another.
import { readFileSync, writeFileSync } from "node:fs";

export const RATE = 24000;
export const EDGE = 192; // samples, 8 ms: kept before and after the voice, and faded
const SILENCE = 0.0025; // quieter than any part of a word, even an f or the end of "bump"
const HOP = 0.005; // seconds between looks at the spectrum
const FRAME = 512;
const BANDS = 16;
const SPAN = 0.25; // seconds of the clip to match

export function readWav(file) {
  const bytes = readFileSync(file);
  for (let at = 12, bits = 32; at < bytes.length; ) {
    const id = bytes.toString("latin1", at, at + 4);
    const size = bytes.readUInt32LE(at + 4);
    if (id === "fmt ") bits = bytes.readUInt16LE(at + 22);
    if (id === "data") {
      if (bits !== 32) throw new Error(`${file} is not 32-bit`);
      const length = Math.min(size, bytes.length - at - 8) / 4;
      return Float32Array.from({ length }, (_, i) => bytes.readFloatLE(at + 8 + 4 * i));
    }
    at += 8 + size + (size & 1);
  }
  throw new Error(`${file} has no sound`);
}

export function writeWav(file, sound) {
  const bytes = Buffer.alloc(44 + 2 * sound.length);
  bytes.write("RIFF", 0);
  bytes.writeUInt32LE(36 + 2 * sound.length, 4);
  bytes.write("WAVEfmt ", 8);
  [16, 0x10001, RATE, 2 * RATE, 0x100002].forEach((word, i) => bytes.writeUInt32LE(word, 16 + 4 * i));
  bytes.write("data", 36);
  bytes.writeUInt32LE(2 * sound.length, 40);
  sound.forEach((value, i) => bytes.writeInt16LE(Math.round(32767 * Math.max(-1, Math.min(1, value))), 44 + 2 * i));
  writeFileSync(file, bytes);
}

/** Without the silence at either end. */
export function trim(sound) {
  const isVoice = (value) => Math.abs(value) > SILENCE;
  return sound.slice(Math.max(0, sound.findIndex(isVoice) - EDGE), sound.findLastIndex(isVoice) + EDGE);
}

/** Seconds into `long` at which `short` starts, and how badly it matches there. */
export function find(short, long) {
  const all = spectra(long);
  const part = spectra(short).slice(0, Math.round(SPAN / HOP));
  let best = { at: 0, misfit: Infinity };
  for (let lag = 0; lag + part.length <= all.length; lag++) {
    let sum = 0;
    part.forEach((bands, i) => bands.forEach((value, b) => (sum += Math.abs(all[lag + i][b] - value))));
    const misfit = sum / part.length / BANDS;
    if (misfit < best.misfit) best = { at: lag * HOP, misfit };
  }
  return best;
}

/** Loudness in each band, log scale, every HOP seconds. */
function spectra(sound) {
  const edges = Array.from({ length: BANDS + 1 }, (_, i) => Math.round(2 * 110 ** (i / BANDS)) + i);
  const looks = [];
  for (let from = 0; from + FRAME <= sound.length; from += HOP * RATE) {
    const hann = (i) => 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / FRAME);
    const re = Float64Array.from({ length: FRAME }, (_, i) => sound[from + i] * hann(i));
    const im = new Float64Array(FRAME);
    transform(re, im);
    looks.push(edges.slice(1).map((end, b) => {
      let energy = 1e-7;
      for (let k = edges[b]; k < end; k++) energy += re[k] ** 2 + im[k] ** 2;
      return Math.log(energy);
    }));
  }
  return looks;
}

/** Fast Fourier transform, in place. */
function transform(re, im) {
  const n = re.length;
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) [re[i], re[j], im[i], im[j]] = [re[j], re[i], im[j], im[i]];
  }
  for (let size = 2; size <= n; size *= 2) {
    for (let k = 0; k < size / 2; k++) {
      const angle = (-2 * Math.PI * k) / size;
      const [cos, sin] = [Math.cos(angle), Math.sin(angle)];
      for (let a = k; a < n; a += size) {
        const b = a + size / 2;
        const [r, i] = [re[b] * cos - im[b] * sin, re[b] * sin + im[b] * cos];
        [re[b], im[b], re[a], im[a]] = [re[a] - r, im[a] - i, re[a] + r, im[a] + i];
      }
    }
  }
}
