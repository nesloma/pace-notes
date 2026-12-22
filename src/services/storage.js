// Same key as the previous version, so a saved token carries over.
const TOKEN = "paceNotes.mapboxToken";
const PREFS = "paceNotes.prefs";
const REVIEWS = "paceNotes.reviews";

export const DEFAULT_PREFS = { wording: "numeric", preferWinding: true, sound: true };

const read = (key) => {
  try {
    return localStorage.getItem(key);
  } catch {
    return null;
  }
};

/** Returns false when the browser refuses, e.g. private mode or a full disk. */
const write = (key, value) => {
  try {
    localStorage.setItem(key, value);
    return true;
  } catch {
    return false;
  }
};

const readJson = (key) => {
  try {
    return JSON.parse(read(key));
  } catch {
    return null;
  }
};

export const loadToken = () => read(TOKEN) ?? "";
export const saveToken = (token) => write(TOKEN, token);

export function loadPrefs() {
  const saved = readJson(PREFS) ?? {};
  return {
    wording: saved.wording === "descriptive" ? "descriptive" : "numeric",
    preferWinding: saved.preferWinding !== false,
    sound: saved.sound !== false,
  };
}
export const savePrefs = (prefs) => write(PREFS, JSON.stringify(prefs));

export function loadReviews() {
  const saved = readJson(REVIEWS);
  return Array.isArray(saved) ? saved : [];
}
export const saveReviews = (reviews) => write(REVIEWS, JSON.stringify(reviews));
