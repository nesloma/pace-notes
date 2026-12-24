import { findCorners } from "./core/corners.js";
import { demoPoints } from "./core/demo-stage.js";
import { Drive } from "./core/drive.js";
import { distance } from "./core/geo.js";
import { joinLegs } from "./core/legs.js";
import { buildPath } from "./core/path.js";
import { curviness, loopWaypoints, pickRoute, rankLoops } from "./core/planner.js";
import { applyReviews, makeReview, putReview, removeReview } from "./core/reviews.js";
import { SimCar } from "./core/sim.js";
import { currentFix, now, watchFixes } from "./services/location.js";
import { Mapbox } from "./services/mapbox.js";
import { Recording } from "./services/recording.js";
import * as storage from "./services/storage.js";
import { Voice } from "./services/voice.js";
import { keepAwake } from "./services/wake-lock.js";
import { createUI } from "./ui/ui.js";

const TICK = 100; // ms
const METRES_PER_MILE = 1609.344;
const LOOP_BEARINGS = [0, 90, 180, 270]; // each one is a paid request
const ROUGH_FIX = 500; // metres of GPS error that would start the route on the wrong road
const NEXT_DOOR = 100; // metres
const TOO_FAR = 500_000; // metres; a longer route takes a phone too long to read

let token = storage.loadToken();
let reviews = storage.loadReviews();
let mapbox = token ? new Mapbox(token) : null;
let request = null; // AbortController of the search in progress
let run = null; // the drive in progress: { drive, recording, stop }
let lastRecording = null;

const voice = new Voice();

let state = {
  screen: "home",
  busy: null,
  error: null,
  token: mask(token),
  settingsOpen: false,
  prefs: storage.loadPrefs(),
  plan: null,
  route: null,
  summary: null,
};
voice.enabled = state.prefs.sound;

const ui = createUI(document.getElementById("app"), {
  saveToken,
  openSettings: () => set({ settingsOpen: true }),
  closeSettings: () => set({ settingsOpen: false }),
  setPref,
  dismissError: () => set({ error: null }),
  findRoute,
  findLoop,
  cancel,
  selectOption,
  startDrive: () => startDrive(state.route),
  startDemo: () => startDrive(makeRoute("Demo stage", "demo", { points: demoPoints(), duration: null })),
  stopDrive: () => endDrive(false),
  openNotes: () => state.route && set({ screen: "notes" }),
  closeNotes: () => set({ screen: "preview" }),
  saveReview,
  resetReview,
  saveRecording: () => lastRecording?.download(),
  goHome() {
    cancel();
    set({ screen: "home", plan: null, route: null, summary: null, error: null });
  },
}, { mapToken: () => token });
ui.render(state);

if ("serviceWorker" in navigator) navigator.serviceWorker.register("./sw.js").catch(() => {});

function set(changes) {
  state = { ...state, ...changes };
  ui.render(state);
}

function mask(value) {
  return value ? `${value.slice(0, 5)}…${value.slice(-4)}` : null;
}

// --- Settings ---------------------------------------------------------------

async function saveToken(text) {
  const candidate = text.trim();
  await task("Checking token…", async (signal) => {
    if (!candidate.startsWith("pk.")) {
      throw new Error("Use a public Mapbox token. It starts with pk.");
    }
    const client = new Mapbox(candidate);
    await client.check({ signal });
    token = candidate;
    mapbox = client;
    storage.saveToken(token);
    return { token: mask(token), settingsOpen: false };
  });
}

function setPref(key, value) {
  const prefs = { ...state.prefs, [key]: value };
  storage.savePrefs(prefs);
  voice.enabled = prefs.sound;
  set({ prefs });
}

// --- Planning ---------------------------------------------------------------

/** Runs one cancellable job; a newer job replaces an older one. */
async function task(message, job) {
  request?.abort();
  const controller = new AbortController();
  request = controller;
  set({ busy: message, error: null });
  try {
    const changes = await job(controller.signal);
    if (request === controller) set({ ...changes, busy: null });
  } catch (error) {
    if (request === controller) {
      set({ busy: null, error: error.name === "AbortError" ? null : error.message });
    }
  } finally {
    if (request === controller) request = null;
  }
}

function cancel() {
  request?.abort();
  request = null;
  set({ busy: null });
}

async function startingPoint(signal) {
  const { point, accuracy } = await currentFix();
  signal.throwIfAborted();
  if (accuracy > ROUGH_FIX) {
    throw new Error("Your position is too rough to plan from. Allow precise location, or go outside and try again.");
  }
  return point;
}

function findRoute(text) {
  if (!text.trim()) return;
  if (!mapbox) return set({ settingsOpen: true });
  return task("Finding the way…", async (signal) => {
    const start = await startingPoint(signal);
    const place = await mapbox.search(text, start, { signal });
    if (!place) throw new Error("Couldn't find that place. Try adding a town.");
    const away = distance(start, place.point);
    if (away > TOO_FAR) {
      throw new Error(`The best match is ${place.name}, too far for one drive. Try adding a town.`);
    }
    const tooClose = `You are already at ${place.name}.`;
    if (away < NEXT_DOOR) throw new Error(tooClose);
    const found = await mapbox.directions([start, place.point], { alternatives: true, signal });
    const routes = found.map((leg) => makeRoute(place.name, "destination", leg)).filter(Boolean);
    if (!routes.length) throw new Error(tooClose);
    const best = pickRoute(routes, state.prefs.preferWinding);
    return preview("destination", place.name, routes, best, (i) =>
      i === best && best > 0 ? "More winding" : i === 0 ? "Quickest" : "Alternative",
    );
  });
}

/** Finds loops of about `size`: { name, min, max } in miles. */
function findLoop(size) {
  if (!mapbox) return set({ settingsOpen: true });
  return task("Looking for a good loop…", async (signal) => {
    const start = await startingPoint(signal);
    const lengths = { min: size.min * METRES_PER_MILE, max: size.max * METRES_PER_MILE };
    const middle = (lengths.min + lengths.max) / 2;
    const results = await Promise.allSettled(
      LOOP_BEARINGS.map((bearing) =>
        mapbox.directions([start, ...loopWaypoints(start, middle, bearing), start], {
          avoid: ["motorway", "ferry"],
          signal,
        }),
      ),
    );
    signal.throwIfAborted();
    const name = `${size.name} loop`;
    const routes = results
      .filter((result) => result.status === "fulfilled")
      .map((result) => makeRoute(name, "loop", withoutUTurns(result.value[0])))
      .filter(Boolean);
    const ranked = rankLoops(routes, lengths).slice(0, 3).map((i) => routes[i]);
    if (!ranked.length) {
      // Water or missing roads one way is normal. A bad token or connection is worth reporting.
      const broken = results.find(({ reason }) => reason && !reason.unroutable);
      throw broken?.reason ?? new Error("No good loop from here. Try another length.");
    }
    return preview("loop", name, ranked, 0, (i) => (i === 0 ? "Best loop" : `Loop ${i + 1}`));
  });
}

function withoutUTurns({ points, duration }) {
  const kept = joinLegs([points]);
  if (kept.length < 2) return { points: kept, duration };
  return { points: kept, duration: (duration * buildPath(kept).length) / buildPath(points).length };
}

/** Null if the points go nowhere. */
function makeRoute(name, kind, { points, duration }) {
  if (!points.some((point) => distance(points[0], point) > 1)) return null;
  const path = buildPath(points);
  return { name, kind, path, duration, corners: applyReviews(findCorners(path), reviews) };
}

function preview(kind, title, routes, best, label) {
  const options = routes.map((route, i) => ({
    id: String(i),
    label: label(i),
    route,
    curviness: curviness(route),
  }));
  return {
    screen: "preview",
    plan: { kind, title, options, selectedId: options[best].id },
    route: routes[best],
  };
}

function selectOption(id) {
  const option = state.plan?.options.find((candidate) => candidate.id === id);
  if (option) set({ plan: { ...state.plan, selectedId: id }, route: option.route });
}

// --- Notes ------------------------------------------------------------------

function saveReview(cornerId, changes) {
  // Review against what the map says, so stored edits never build on each other.
  const generated = findCorners(state.route.path).find((corner) => corner.id === cornerId);
  if (!generated) return;
  const unedited = { ...generated, remark: "", muted: false };
  const edits = Object.fromEntries(
    Object.entries(changes).filter(([key, value]) => (value ?? "") !== (unedited[key] ?? "")),
  );
  try {
    updateReviews(putReview(reviews, makeReview(generated, edits)));
  } catch (error) {
    set({ error: error.message });
  }
}

function resetReview(cornerId) {
  const corner = state.route.corners.find((candidate) => candidate.id === cornerId);
  if (corner) updateReviews(removeReview(reviews, corner));
}

function updateReviews(next) {
  reviews = next;
  const saved = storage.saveReviews(reviews);
  const options = state.plan.options.map((option) => ({
    ...option,
    route: {
      ...option.route,
      corners: applyReviews(findCorners(option.route.path), reviews),
    },
  }));
  set({
    plan: { ...state.plan, options },
    route: options.find((option) => option.id === state.plan.selectedId).route,
    error: saved ? null : "This browser won't store your changes. They last until you close it.",
  });
}

// --- Driving ----------------------------------------------------------------

function startDrive(route) {
  if (run || !route) return;
  cancel();
  voice.unlock(); // must happen inside the tap
  const drive = new Drive(route, { wording: state.prefs.wording });
  const recording = new Recording(route, state.prefs.wording);
  const releaseScreen = keepAwake();
  let pendingFix = null;

  const onFix = (fix) => {
    pendingFix = fix;
    recording.add(fix);
  };
  const stopSource =
    route.kind === "demo" ? simulate(route, onFix) : watchFixes(onFix, onLocationError);

  const timer = setInterval(() => {
    const time = now();
    const fix = pendingFix;
    pendingFix = null;
    const view = drive.step({ time, fix, busy: voice.busy });
    run.view = view;
    if (view.say) {
      voice.say(view.say.text);
      recording.called(time, view.s, view.say.text);
    }
    ui.drive(view, route);
    if (view.status === "finished") endDrive(true);
  }, TICK);

  run = {
    recording,
    view: null,
    stop() {
      clearInterval(timer);
      stopSource();
      releaseScreen();
    },
  };
  set({ screen: "drive", route, summary: null, error: null });
}

function onLocationError(error) {
  // The drive screen already shows a lost signal; only a refusal needs action.
  if (!error.fatal) return;
  endDrive(false);
  set({ error: error.message });
}

/** Drives the route with a pretend car, reporting once a second like a phone does. */
function simulate(route, onFix) {
  const car = new SimCar(route);
  let sinceFix = Infinity;
  let last = now();
  const timer = setInterval(() => {
    const time = now();
    const elapsed = Math.min(time - last, 1);
    last = time;
    const { fix } = car.step(elapsed);
    sinceFix += elapsed;
    if (sinceFix < 1) return;
    sinceFix = 0;
    onFix({ ...fix, time });
  }, TICK / 2);
  return () => clearInterval(timer);
}

function endDrive(finished) {
  if (!run) return;
  const { recording, view, stop } = run;
  stop();
  run = null;
  // Let the final call finish on arrival, but stop at once when asked to.
  if (!finished) voice.stop();
  lastRecording = recording;
  if (!view) return set({ screen: state.plan ? "preview" : "home" });
  set({
    screen: "summary",
    summary: {
      name: recording.route.name,
      finished,
      stats: view.stats,
      canSave: recording.worthSaving,
    },
  });
}
