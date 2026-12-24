# Architecture

**The idea:** a co-driver in your phone. It looks at the road ahead, turns the
geometry into rally-style pace notes, and speaks each one early enough to be useful.

```
route points ─► path ─► corners ─► reviews ─► (fixed for the drive)
                                                 │
GPS fix ─► tracker (where am I on the path?) ─► caller (what to say now?) ─► voice + HUD
```

## Rules

1. `src/core/` is the product. Pure JavaScript: no DOM, no network, no storage, no
   `Date.now()`, no `Math.random()`. Time is passed in. It is what gets ported to Swift,
   so write plain functions, plain data and small classes; avoid JS-only cleverness.
2. Core is SI: metres, seconds, m/s, compass degrees. Points are `[lng, lat]`.
   Miles and mph exist only in `src/ui/`.
3. `src/services/` wraps one platform or network capability per file.
4. `src/ui/` draws state and reports intent. It makes no driving decisions.
5. `src/app.js` is the only file that knows about all three.
6. No build step, no runtime dependencies. Native ES modules. Tests: `node --test`.
7. Nothing shown or spoken may claim a safe speed, grip, or hazard. Notes are drafts
   from map geometry.

## Data

```js
Path    = { points: [[lng,lat]], s: [metres from start], headings: [deg per segment], length }

Corner  = {
  id: "c12",               // unique within one route only
  dir: "L" | "R",
  grade: 1..6,             // grade to speak first. 1 tightest, 6 gentlest
  tightGrade: 1..6,        // tightest part; use for colour and timing
  shape: null | "hairpin" | "square",
  change: null | { kind: "tightens" | "opens", grade: 1..6 },
  long: boolean,
  angle, radius,           // degrees turned; tightest sustained radius
  entry, apex, exit,       // metres along the path
  at: [lng,lat], heading,  // of the apex
  // added by applyReviews:
  reviewed: boolean, muted: boolean, remark: null | string,
}

Route   = { name, kind: "destination" | "loop" | "demo", path: Path, corners: Corner[], duration /* s */ }

Fix     = { point, accuracy /* m */, speed /* m/s or null */, heading /* deg or null */, time /* s */ }
```

## Core modules

| File | Exports |
| --- | --- |
| `geo.js` | `rad deg clamp turnBetween offset distance heading travel` |
| `path.js` | `buildPath(points)` (merges points under 2 m apart, cuts small overshoots), `pointAt(path, s)`, `slice(path, from, to)`, `placesNear(path, point, reach)` |
| `corners.js` | `findCorners(path)`, `gradeForRadius(r)`, `GRADE_RADII` |
| `notes.js` | `noteFor(corner, wording, { brief })`, `phraseFor(corners, wording)`, `speechSeconds(text)`, `WORDINGS = ["numeric","descriptive"]` |
| `reviews.js` | `makeReview(corner, changes)`, `applyReviews(corners, reviews)`, `putReview(reviews, review)`, `removeReview(reviews, corner)`, `reviewFor(reviews, corner)` |
| `caller.js` | `class Caller` |
| `tracker.js` | `class Tracker` |
| `drive.js` | `class Drive` ties tracker and caller together, plus trip stats |
| `planner.js` | `curviness(route)`, `retraced(path)`, `pickRoute(routes, preferWinding)`, `loopWaypoints(...)`, `rankLoops(routes, { min, max })` |
| `legs.js` | `joinLegs(legs)`: separately planned legs as one line, with every U-turn cut out |
| `sim.js` | `class SimCar(route)`: a simulated car that emits fixes |
| `demo-stage.js` | `demoPoints()` |

### Caller

`new Caller(corners, wording)`; `step({ s, speed, time, busy }) → null | { text, corners }`;
`status(id) → "pending" | "called" | "missed"`; `rewind(s)` makes corners with entry beyond `s`
pending again.

Timing is physical rather than a table of lead times. The phrase must *finish* with enough
road left to react and slow comfortably: start at
`entry - reaction·v - braking(v → √(a·radius)) - v·speechSeconds(text)`.
If the next corner would need calling before this phrase ends, chain it into the
same phrase (at most 3 corners). If a full note no longer fits before the entry, use the
brief form; if even that is too late, mark it missed and move on: never speak about a corner
the car is already in. `busy` (voice still talking) defers the call. Muted corners are skipped.

### Tracker

`new Tracker(path)`; `step(fix) → { status, s, lateral }`, status one of
`"locating" | "on" | "off" | "wrong-way"`.

An online map matcher holding several hypotheses at once ("I am at s"), each scored by
lateral error, heading agreement, and agreement with speed × time. That one mechanism must
handle loops whose start and finish coincide, out-and-back roads, hairpin legs 15 m apart,
parallel roads, GPS spikes, and leaving and rejoining the route. Stay `"locating"` while two
distant hypotheses are both credible: silence beats a confident wrong call.

### Drive

`new Drive(route, { wording })`; `step({ time, fix?, busy? }) → View`. Called ~10×/s, with `fix` only
when a new one arrived; position is dead-reckoned briefly in between.

```js
View = {
  status: "waiting" | "weak-gps" | "locating" | "on" | "off" | "wrong-way" | "finished",
  s, speed, point, heading,
  next: [{ corner, distance, called }],      // up to 4 ahead, nearest first; distance to entry; 0 while in it
  say: null | { text, corners },
  stats: { distance, time, topSpeed, called },
}
```

## Services

| File | Exports |
| --- | --- |
| `mapbox.js` | `class Mapbox { constructor(token, fetch) ; check(); search(text, near); directions(points, { alternatives, signal }) }` → `[{ points, length, duration }]` |
| `location.js` | `currentFix()`, `watchFixes(onFix, onError) → stop()` |
| `voice.js` | `class Voice { enabled; busy; unlock(); say(text); stop() }` |
| `wake-lock.js` | `keepAwake() → release()` |
| `recording.js` | `class Recording { add(fix); called(time, s, text); worthSaving; download() }`: route, raw fixes and calls, enough to replay a drive |
| `storage.js` | `loadToken saveToken loadPrefs savePrefs loadReviews saveReviews` |

## UI

`createUI(root, actions, { mapToken }) → { render(state), drive(view, route) }`. `render` runs on any state change;
`drive` runs ~10×/s and must only touch what moved.

```js
state = {
  screen: "home" | "preview" | "notes" | "drive" | "summary",
  busy: null | "message", error: null | "message",
  token: null | "masked token", settingsOpen: boolean,
  prefs: { wording, preferWinding, sound },
  plan: null | { kind, title, options: [{ id, label, route, curviness /* 0-100 */ }], selectedId },
  route: null | Route,            // selected option's route, or the route being driven
  summary: null | { name, finished: boolean, stats, canSave: boolean },
}

actions = {
  saveToken(text), openSettings(), closeSettings(), setPref(key, value), dismissError(),
  findRoute(text), findLoop({ name, min, max } /* miles */), cancel(),
  selectOption(id), startDrive(), startDemo(), stopDrive(),
  openNotes(), closeNotes(), saveReview(cornerId, changes), resetReview(cornerId),
  saveRecording(), goHome(),
}
changes = { dir, grade, shape, remark, muted }   // any subset
```

`src/ui/map/` holds two interchangeable map views with the same methods,
`{ setRoute(route), setCar(point, heading), overview(), follow(), onPan(fn), destroy() }`:
`stage-map.js` (canvas, no network, always works) and `mapbox-map.js` (loaded on demand when
there is a token). The demo always uses `stage-map.js`.

## The iPhone app

`ios/PaceNotesCore` is `src/core/` in Swift, file for file, and must give the same answers.
`spec/vectors.json` holds them: corners, notes, a review, and whole drives. After an intended
engine change, run `npm run vectors`, review the diff, and change both engines together.

`ios/PaceNotes` is the app. Its look and wording are specified in `ios-design.md`.

| Part | Does |
| --- | --- |
| `AppModel` | All state and actions; the ten-times-a-second drive loop |
| `Planner` | Places and lengths into routes with notes |
| `Services/` | Core Location, speech, MapKit search and directions, storage, recordings |
| `Parts/RouteMap` | The map: whole route, or following the car |
| `Screens/` | One file per screen |

MapKit has no stops along the way, so a loop is four routes joined end to end. Each leg ignores
which way the car arrived, so `joinLegs` then cuts out every U-turn and the road driven there
and back to it, and building the path cleans up small overshoots at the joins. A leg can also
start on another road than the last one ended on; then the last leg is asked for again, to
there. Apple limits how often an app may ask, so legs are requested one at a time and the
search ends at the first good loop.
