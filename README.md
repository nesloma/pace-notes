# Pace Notes

A co-driver in your phone. Pick a destination or ask for a winding loop, and it
reads the road ahead from the map, turns it into rally-style pace notes, and
speaks each one just early enough: "left 4 tightens 2, into right hairpin".

Live: https://nesloma.github.io/pace-notes/

## iPhone app

Open `ios/PaceNotes.xcodeproj` in Xcode 26 or later. Under **Signing & Capabilities**, pick your
team (and change the bundle identifier if Xcode says it is taken), then run it on your phone.
It needs iOS 17. There are no keys or accounts to set up: maps, search and routes come from Apple.

It also has a **CarPlay** screen, but that shows in a car only once Apple has approved the app for it.
[docs/architecture.md](docs/architecture.md#carplay) says how to ask, and what to change then.

Without a Mac, start the **iOS** workflow by hand on GitHub's Actions page. It tests and builds the app
and saves a screenshot of each screen with the run.

## Try it

```bash
npm start        # then open http://localhost:8080
```

The demo stage needs nothing. Real routes need a public
[Mapbox token](https://account.mapbox.com/access-tokens/), kept only in your browser,
and location access.

## How notes read

Direction, then grade: **1** is the tightest, **6** the gentlest. A corner may be a
*hairpin* or *square* (90°), may *tighten* or *open*, and may be *long*. Corners that
come close together are read as one phrase: *into* (no gap), *and* (a short gap), or
the metres between them.

The iPhone app also calls crests, where the road drops from sight: *left 4 over crest*, or
*crest, 100, right 1*. At junctions it says which way to go, *turn left, 200, right 3*, with an early
*in 300, turn left* where there is time. If you leave the route it finds a new way, by itself or when you
press *Reroute*. The next corner is also on the Lock Screen and CarPlay's Dashboard.

Notes are drafts from map geometry. They cannot see grip, surface, visibility or
traffic. While parked you can correct them, and corrections come back on any later
route over the same bend.

## Development

No build step and no dependencies. Needs Node 22 or newer for tests.

```bash
npm run validate   # syntax and tests
npm run shell      # after adding or removing a file in src/, refresh the offline list
```

[docs/architecture.md](docs/architecture.md) describes how it fits together. The short
version: `src/core/` is the co-driver, with no browser code in it so it can be ported to
iOS; `src/services/` talks to the phone and Mapbox; `src/ui/` draws; `src/app.js` connects them.
