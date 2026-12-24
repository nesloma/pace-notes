import { roundMetres } from "../core/notes.js";

// The only place metres become miles and m/s become mph.
const METRES_PER_MILE = 1609.344;

export function miles(metres) {
  const value = metres / METRES_PER_MILE;
  return `${value < 100 ? value.toFixed(1) : Math.round(value)} mi`;
}

export const mph = (metresPerSecond) => String(Math.round((metresPerSecond * 3600) / METRES_PER_MILE));

export function duration(seconds) {
  if (!Number.isFinite(seconds)) return "–";
  const minutes = Math.max(1, Math.round(seconds / 60));
  if (minutes < 60) return `${minutes} min`;
  return `${Math.floor(minutes / 60)} h ${String(minutes % 60).padStart(2, "0")}`;
}

/** Stage time: 4:07 or 1:04:07. */
export function clock(seconds) {
  const total = Math.max(0, Math.round(seconds));
  const pad = (n) => String(n).padStart(2, "0");
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  return h ? `${h}:${pad(m)}:${pad(total % 60)}` : `${m}:${pad(total % 60)}`;
}

/** Distance to a corner, in rally metres. Rounded as the voice does, so the digits do not flicker. */
export function cornerDistance(metres) {
  const rounded = roundMetres(metres);
  if (rounded >= 1000) return { value: (metres / 1000).toFixed(1), unit: "km" };
  return { value: String(rounded), unit: "m" };
}

export const count = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
