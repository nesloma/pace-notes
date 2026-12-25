# Architecture

**The idea:** a co-driver in your phone. It looks at the road ahead, turns the
geometry into rally-style pace notes, and speaks each one early enough to be useful.

```
route points ─► path ─► corners ─► reviews ─► (fixed for the drive)
                                                 │
GPS fix ─► tracker (where am I on the path?) ─► caller (what to say now?) ─► voice + HUD
                                                 ▲
                                   pace (when will the car be where?)
```

Crests join the corners if the heights of the road are known, and turns if the route came with written
directions. Only the iPhone app asks for either.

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
  // added by joinCrests:
  crest: null | metres,    // along the path, of the crest in the corner, or of the one that hides it
}

Crest   = { id: "crest3", kind: "crest", entry, exit /* the same place */, at, heading, muted /* by reviewCrests */ }

Turn    = {
  id: "turn2", kind: "turn",
  way: "left" | "right" | "sharp …" | "bear …" | "keep …" | "exit …" | "exit" | "straight" | "back" | "finish",
  roundabout: null | 0..8, // the exit to take; 0 if the directions do not number it
  road: null | name,       // shown, never spoken
  entry, exit, at, heading,
  corners: [ids],          // that are the junction itself: the turn is called in their place
  muted: false, crest,     // as in a corner
}

Route   = { name, kind: "destination" | "loop" | "demo", path: Path, corners: Corner[], crests?: Crest[], turns?: Turn[], duration /* s */ }

Fix     = { point, accuracy /* m */, speed /* m/s or null */, heading /* deg or null */, time /* s */ }
```

## Core modules

| File | Exports |
| --- | --- |
| `geo.js` | `rad deg clamp turnBetween offset distance heading travel` |
| `path.js` | `buildPath(points)` (merges points under 2 m apart, cuts small overshoots), `pointAt(path, s)`, `slice(path, from, to)`, `placesNear(path, point, reach)` |
| `corners.js` | `findCorners(path)`, `gradeForRadius(r)`, `GRADE_RADII` |
| `crests.js` | `heightPoints(path)`, `findCrests(path, heights)`, `pointsBeside(path, crests)`, `confirmCrests(crests, heights)`, `joinCrests(corners, crests)` |
| `turns.js` | `findTurns(path, corners, legs)`, `readDirection(text)`, `joinTurns(notes, turns)` |
| `notes.js` | `noteFor(note, wording, { brief })`, `phraseFor(notes, wording, { brief })`, `warningFor(turn, metres)`, `hasCrest(corner)`, `roundMetres(metres)`, `speechSeconds(text)`, `WORDINGS = ["numeric","descriptive"]` |
| `reviews.js` | `makeReview(corner, changes)`, `applyReviews(corners, reviews)`, `reviewCrests(crests, reviews)`, `putReview(reviews, review)`, `removeReview(reviews, corner)`, `reviewFor(reviews, corner)` |
| `pace.js` | `class Pace`: predicts how the car will move along the road ahead |
| `caller.js` | `class Caller` |
| `tracker.js` | `class Tracker` |
| `drive.js` | `class Drive` ties tracker and caller together, plus trip stats |
| `planner.js` | `curviness(route)`, `retraced(path)`, `pickRoute(routes, preferWinding)`, `loopWaypoints(...)`, `rankLoops(routes, { min, max })` |
| `legs.js` | `joinLegs(legs)`: separately planned legs as one line, with every U-turn cut out |
| `sim.js` | `class SimCar(route)`: a simulated car that emits fixes, driving as `Pace` expects |
| `demo-stage.js` | `demoPoints()` |

A *note* below is a corner, a crest or a turn. Distances along the road are always rounded by
`roundMetres`, spoken or shown: to 10 m up to 100 m, then to 50 m.

### Pace

The one model of how a car moves: this driver's cruising speed, comfortable cornering, gentle
braking in proportion to it, and speeding up again. `learn` corrects the first two from the drive
itself. The caller times notes by it, `Drive` moves the car along it between fixes and for 6 s
without any, and the demo car drives by it. Nothing it says may be shown or spoken as a speed.

`learn({ s, speed, time })`; `ahead(notes, s, speed) → [{ note, entry, seen, slowing }]` in seconds from
now; `slowingFor(s, speed) → Corner | null`; `after(seconds, s, speed) → { s, speed }`;
`limits(from, to) → [m/s]` every 5 m.

### Caller

`new Caller(notes, wording, { corners, seconds })`, with notes from `joinCrests` and `joinTurns`,
`corners` all that the car slows for, those that are junctions too, and `seconds(text)` the time
the voice takes, if known; `step({ s, speed, time, busy }) → null | { text, corners }`;
`open({ time, busy })` says the corners in the first 110 m while the car still waits at the start: on a
loop it is only placed on the route after 20 to 100 m. `status(id) → "pending" | "called" | "missed"`;
`rewind(s, time)` makes notes beyond `s` pending again, but for those only just heard.
`corners` never holds a crest or a turn, and neither is counted as called.

A phrase must *end* 1.2 s before the car will start slowing for its corner, going by `Pace`: not by a
table of lead times, nor by the speed the car happens to have now. If the next corner would need
calling before this phrase ends, it shares the phrase (at most 3 corners). So does one that the road
runs straight into, or that the same crest hides, if its own call would come before the car is a second
into the corner in front: heard then, it sounds like that corner. A full note that no longer fits
before the entry gives way to the brief form, without crests;
if even that is too late the corner is marked missed: never speak about a corner the car is already
in. If the car turns out to be further back, the corner is open again. Muted ones are skipped.

- **Again.** A corner that needs slowing for is called again if its note would be over 9 s old by then,
  as after a stop or behind a truck. The next time that takes 18 s, then 36 s, or in a queue one corner
  would sound like five.
- **One at a time.** While the car slows for one corner, no other tight one (1 to 3) is named, unless the
  road runs straight from one into the other.
- **Turns** are called like corners. Early word of the next one, "in 300, turn left", is given once, from
  25 s before it and no nearer than 125 m, if 4 s of silence are left before the next phrase.
- **A stuck voice.** `busy` defers a call, but only for twice the time the last phrase takes, and 2 s, or
  for 4 s at the start. Then the voice is taken to be stuck and is given the next call, so it must drop
  whatever it still holds.

### Crests

A crest is where the road drops from a driver's sight. `findCrests` finds likely ones from the ground's
height every 10 m; `confirmCrests` keeps those that also show 4 m to the left and right, at 18 points
each (`pointsBeside`). So most of a route needs one line of heights, not three. Unknown heights are
null and cost only the crests near them; bridges and tunnels are steeper than any road and are left out.
The same crests are found in both directions.

`joinCrests` puts them among the corners. They are called in the order of the road, with the words used
between corners: "left 4 over crest" if it is in the corner, else "crest into left 4", "crest, 100, right 1",
"left 4 into crest". Every corner up to 120 m behind a crest is told before the crest.

### Turns

`legs` holds, for each separately planned part of a route, its steps: `{ text, points }`, a stretch of road
and what the directions say to do at the end of it. `findTurns` puts each junction on the path and reads
its text, which has to be English. On a loop, with its U-turns cut out, the route may meet a junction from
another side than its leg did, or leave it by another road. Then the directions do not hold, and the
shape of the road says which way to turn. A bend that is the junction itself is not called as a corner as well.
The last turn is the finish.

### Tracker

`new Tracker(path)`; `step(fix) → { status, s, lateral }`, status one of
`"locating" | "on" | "off" | "wrong-way"`.

An online map matcher holding several hypotheses at once ("I am at s"), each scored by
lateral error, heading agreement, and agreement with speed × time. That one mechanism must
handle loops whose start and finish coincide, out-and-back roads, hairpin legs 15 m apart,
parallel roads, GPS spikes, and leaving and rejoining the route. Stay `"locating"` while two
distant hypotheses are both credible: silence beats a confident wrong call.

### Drive

`new Drive(route, { wording, seconds })`; `step({ time, fix?, busy? }) → View`. Called ~10×/s, with `fix`
only when a new one arrived; between fixes the car goes on as `Pace` predicts, for up to 6 s.

```js
View = {
  status: "waiting" | "weak-gps" | "locating" | "on" | "off" | "wrong-way" | "finished",
  s, speed, point, heading,
  next: [{ corner, distance, crest, called }], // up to 4 corners or turns ahead, nearest first; distance to entry, 0 while in it;
                                             // crest: null | metres to one before or in the corner, if still ahead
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
`spec/vectors.json` holds them: corners, notes, a review, crests from real heights and over made-up
hills, and whole drives, among them one without GPS at times, one with a stop, one with a stuck voice,
one over crests, one in a queue, one behind a slow car and one that leaves the route. After an intended
engine change, run `npm run vectors`, review the diff, and change both engines together.

`ios/PaceNotes` is the app. Its look and wording are specified in `ios-design.md`.

| Part | Does |
| --- | --- |
| `AppModel` | All state and actions, one for the phone and the car; the ten-times-a-second drive loop |
| `Planner` | Places and lengths into routes with notes |
| `Services/` | Core Location, speech, MapKit search and directions, storage, recordings |
| `Parts/RouteMap` | The map: whole route, or following the car |
| `Screens/` | One file per screen |
| `CarPlay/` | The car's screen: `CarPlayScene` has the map, `CarGuide` everything over it |
| `../Live/` | The extension that draws the live display |
| `../Shared/` | What the app and the extension both draw with: colours, signs, the live display |

MapKit has no stops along the way, so a loop is four routes joined end to end. Each leg ignores
which way the car arrived, so `joinLegs` then cuts out every U-turn and the road driven there
and back to it, and building the path cleans up small overshoots at the joins. A leg can also
start on another road than the last one ended on; then the last leg is asked for again, to
there. Apple limits how often an app may ask, so legs are requested one at a time and the
search ends at the first good loop.

Three files of the core have no twin in `src/core/`: `Sign.swift` and `Display.swift`, for drawing, and
`Rejoin.swift`.

### Leaving the route

After 6 s off the route, or 12 s the wrong way along it, and at most every 20 s, `Planner.wayOn` asks Maps for
another way. "Reroute" asks at once.

- **To a place:** a new way there from here. Whoever chose a winding route gets the most winding of what Maps
  offers.
- **On a loop:** a way back to the loop, `rejoinPlace` choosing where. `rejoin` makes one route of that road and what
  is left of the loop, with new corners, and the crests and turns that are still on it. A driver who leaves the
  way back too, or presses "Reroute", is taken to a place 2 km further on instead.

Maps does not know which way the car is facing, so it is asked for several roads, and those that begin by turning
round (`goesOn`) are used only if there is no other. If Maps refuses or there is no connection, the screen says
so, the old route stays, and notes start again on it.

### The live display

A Live Activity shows the next two notes on the Lock Screen, in the Dynamic Island and, from iOS 26, on CarPlay's
Dashboard. It needs no approval from Apple. `LiveDisplay` sends `LiveDrive.ContentState`, at once when the next
note changes and otherwise at most once a second; the extension draws it and knows nothing else.

- All that is sent has to fit in 4 KB, so signs are sent as whole tenths.
- Apple does not say how soon a phone shows an update. The bar empties by itself in between, and 25 s after the last
  update the corner is replaced by "Open Pace Notes", since it may be long past.
- It can only be started with the app in front.

### CarPlay

The car's screen shows the same `AppModel` as the phone, so a drive can be started on either and
ended on the other. Apple draws the buttons, lists, cards and alerts; the app gives it what to say, and the map.
Corners and turns are the *maneuvers* of a navigation session.

**Apple has to approve it.** Ask at https://developer.apple.com/contact/carplay/ for a navigation app. Once the
permission is on the app's identifier, let phones have it too: in the project's build settings,
`CODE_SIGN_ENTITLEMENTS` = `CarPlay.entitlements`, which until then is set for the simulator only, as a phone
refuses an app that claims it without approval.

Learnt the hard way:

- CarPlay replaces a card colour that has less than 7:1 contrast with both black and white.
- `resumeTrip` is only for after `pauseTrip(for: .rerouting)`; after another pause it crashes the app. New
  `upcomingManeuvers` end any pause, so it is not used.
- A simulator checks such rules only if CarPlay has been switched on in it. Xcode 27.3 has no window for a
  car's screen, so `-show car` draws a sketch of one: see `ios-design.md`.
