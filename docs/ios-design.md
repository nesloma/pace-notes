# iPhone design

The visual and wording spec for the SwiftUI app. Drawn screens are on the design canvas
"Pace Notes for iPhone"; where the two differ, this file wins. Data names (`Corner`, `Route`,
`View`, `status`) are those in `architecture.md`.

- iOS 17 or later, iPhone only, portrait and landscape. Sizes are points.
- Parked screens use system navigation, sheets, lists and controls. Only the drive screen,
  the corner sign and the grade scale are custom.
- Nothing may state or imply a safe speed, grip or hazard.

## 1. Colour

Asset catalogue names. "Night" is dark appearance. Drive and grade colours never change with
appearance.

| Name | Day | Night | Use |
| --- | --- | --- | --- |
| `ground` | #F2F2F7 | #000000 | Home, search, settings background |
| `card` | #FFFFFF | #1C1C1E | Preview, notes, editor, summary, short sheets, grouped rows |
| `ink` | #121412 | #FFFFFF | Text, icons, app tint |
| `soft` | #5C5C61 | #AEAEB2 | Secondary text |
| `line` | #C6C6C8 | #38383A | 1 pt separators |
| `fill` | #E3E3E8 | #2C2C2E | Secondary buttons, fields, chips, selected route row |
| `yellow` | #FFD500 | same | The one main button per screen; "off route" |
| `red` | #E02B20 | same | Stop square, End drive, "wrong way" |
| `driveGround` | #121412 | same | Drive background |
| `driveLine` | #4B524B | same | Drive separators |
| `driveButton` | #2A2F2A | same | Drive buttons |
| `driveSoft` | #A9B0A9 | same | Speed unit |
| `driveTrack` | #363C36 | same | Empty part of the countdown bar |

| Grade | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| `grade1`…`grade6` | #FF5247 | #FF8F3A | #FFCE3D | #ECF3BD | #93D7F2 | #5F9FF2 |

- Text and arrows on `yellow` or a grade colour are always #121412. On `red`, white.
- A corner's colour is `tightGrade`, not `grade`. Colour never appears without its number, word or arrow.
- Never use a grade colour as text on a light background.
- Set `.tint(ink)` at the root. Switches keep the system green: `.tint(.green)`.

## 2. Type

System font (SF Pro), default width.

**Parked screens** use text styles, so they follow Dynamic Type at every size. No fixed-height
text containers; screens scroll.

| Role | Style, weight |
| --- | --- |
| Screen title in content | `.largeTitle` bold |
| Section heading | `.title2` bold |
| Main button | `.title3` bold |
| Secondary button | `.body` semibold |
| Note text in the list | `.title3` semibold |
| Body, fields | `.body` |
| Captions, facts | `.subheadline`, `soft` |
| Safety text, figure captions, map key ends | `.footnote`, `soft` |

At accessibility sizes (`dynamicTypeSize.isAccessibilitySize`): side-by-side buttons stack, main
button last; loop lengths become a menu picker; the note list drops the gap column to a line above
the note; the grade scale keeps its size (it is a picture).

**The drive screen** uses fixed sizes derived from the screen, because the layout must never move.
It ignores Dynamic Type except for the hold message detail (`.title2`, capped at `.accessibility1`).
Numbers use `.monospacedDigit()`.

## 3. Shared parts

- Side margin 16 (plus safe area). Gap between sections 28, inside a section 12.
- **Main button:** full width, min height 56, corner radius 14 continuous, `yellow`, text #121412.
- **Secondary button:** min height 50 (56 beside a main button), radius 14, `fill`, text `ink`.
- **Plain button:** min height 44, text `ink` semibold, no background.
- Pressed: opacity 0.7. Disabled: opacity 0.35. Every target is at least 44 x 44.
- **Grade scale:** six equal columns, gap 4, for grades 1 to 6.

### Distances

`road(m)`, for anything along the road:
under 1000 m, round to the nearest 10: `"340 m"`. From 1000 m, miles with one decimal: `"0.8 mi"`.
`miles(m)`, for trip lengths: `m / 1609.344`, one decimal below 100, none from 100: `"2.3 mi"`.
Never show kilometres.

`link(previous, corner)`, the road leading to a corner: `gap = corner.entry - previous.exit`
(or `corner.entry` for the first corner on the route). If there is a previous corner and `gap <= 20`,
`"into"`; otherwise `road(gap)`.

`duration(s)`: `"–"` if unknown; at least `"1 min"`; from 60 minutes `"1 h 05"`.
`clock(s)`: `"4:34"`, `"1:04:07"`.

### Grade mark and rest of note

- `mark(corner)`: `"Hairpin"` or `"Square"` when it has a shape; `"5›3"` (U+203A) when it tightens;
  otherwise the grade number.
- `numberMark(corner)`: the same without the words: a shaped corner gives its `tightGrade`.
- `line(corner)`: the engine's `noteFor(corner, wording)` with a capital first letter: `"Left 5 tightens 3 long"`.
- `rest(corner)`: what the big sign leaves out. With numeric wording: `noteFor(corner)` minus its first
  two words (direction, and grade or shape), then minus leading commas and spaces: `"opens 5 long"`, `"crest"`, often
  empty. With descriptive wording: the whole `line(corner)`, because the voice does not say the number.

## 4. Corner sign

One `Shape`-based view, `CornerSign(corner)`, drawn in a square. You arrive from the bottom at the ball
and leave by the arrow. Build it in local units (y down, turn centre side = the way it turns):

```
side    = dir == "L" ? -1 : 1
degrees = hairpin: clamp(angle, 165, 205)   square: 90   otherwise: clamp(angle, 22, 215)
radius  = hairpin: 15   square: 5   otherwise: 12 + 6 * grade + (long ? 10 : 0)     // grade, not tightGrade
leadIn  = 42
leadOut = hairpin: 40   otherwise: 44
turn    = degrees in radians
steps   = max(6, ceil(degrees / 6))

points: (0, leadIn)
        for i in 0...steps, t = turn * i / steps:
            (side * radius * (1 - cos t),  -radius * sin t)
        last + (side * sin(turn) * leadOut,  -cos(turn) * leadOut)
```

Fit to a 100 x 100 box: margin 17, `scale = 66 / max(width, height, 1)` of the points' bounds, both axes
alike, bounds centred on (50, 50). Then, in box units:

- `end` = last point; `before` = the latest point more than 6 from `end`; `a` = angle of `before → end`.
- **Road:** polyline through all points, but the last moved back 6 along `a`. Stroke 11, round joins, butt caps.
- **Ball:** circle radius 9 at the first point.
- **Arrowhead:** filled triangle at `end`, `at(f, c) = end + f(cos a, sin a) + c(-sin a, cos a)`:
  `at(12, 0)`, `at(-10, 16)`, `at(-10, -16)`.

Scale the box to the view. Ink is one colour; the background is a plain rectangle. Compute the path once per corner.

Check values for right-hand corners (box units, ±0.1). Left is the mirror image, `x → 100 - x`.

| grade, angle, shape, long | Ball | Road end | Arrow tip |
| --- | --- | --- | --- |
| 1, 178, hairpin | 31.8, 83.0 | 68.0, 74.1 | 68.6, 92.0 |
| 1, 90, square | 17.0, 81.7 | 77.0, 18.3 | 95.0, 18.3 |
| 2, 105 | 17.0, 79.9 | 77.2, 29.6 | 94.6, 34.2 |
| 3, 80 | 21.6, 83.0 | 72.5, 18.0 | 90.2, 14.9 |
| 3, 110, long | 17.0, 78.5 | 77.4, 31.6 | 94.3, 37.7 |
| 4, 58 | 31.3, 83.0 | 63.6, 20.2 | 78.9, 10.6 |
| 5, 40 | 37.8, 83.0 | 58.4, 21.6 | 70.0, 7.8 |
| 6, 26 | 42.2, 83.0 | 55.1, 22.4 | 63.0, 6.2 |

**Road drawing** (note editor, left picture): the same fit and drawing, but the points are the real path from
`max(0, entry - 30)` to `min(length, exit + 30)`, in local metres, turned so the heading at `entry - 5` points up.

VoiceOver: a sign on its own is an image labelled `line(corner)`; beside its own text it is hidden.

## 5. Map

MapKit, `.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false)`.
No compass, scale or pitch control. Apple's Maps and Legal marks stay visible: never cover the bottom-left
160 x 32 of a map with our controls.

| | Overview (preview) | Follow (drive) |
| --- | --- | --- |
| Appearance | Follows the system | Always dark |
| Road casing | #121412, 11 wide | #121412, 20 wide |
| Road | #FFFFFF, 7 wide | #FFFFFF, 14 wide |
| Corner, entry to exit | grade colour, 7 wide | grade colour, 14 wide |
| Marker | 26 square, radius 4 | 32 square, radius 4 |

- Round caps and joins on casing and road; butt caps on corner spans.
- Marker: grade colour, 2 pt #121412 border, `tightGrade` in 15 pt (20 pt in follow) heavy, at the apex.
  Where markers would overlap, keep the tighter; if equal, the earlier. Muted corners get neither colour nor marker.
- Start: white circle, 16 across, 3 pt #121412 border. Finish: 24 square, 3 x 3 black and white check, radius 4, 2 pt border.
- Overview camera fits the route with 40 pt padding on every side.
- Follow camera: no pitch, heading up, car 70% of the way down the map. Road shown ahead of the car: 14 seconds of travel, between
  250 m and 900 m, changing smoothly. Below 2 m/s keep the last heading. Show markers only for the four next corners.
- Car, status `on` only: white arrow 44 x 52 with 4 pt #121412 border; points, from its centre: (0, -26), (22, 26), (0, 13), (-22, 26).
- Every other status: no arrow. Show the last known position as a 18 pt white dot with 3 pt #121412 border inside a circle of
  GPS accuracy (white 16% fill, 2 pt dashed white line, dash 6 6). No fix yet: show the overview of the route and no dot.
- **Recenter:** appears only after the user moves the map. Bottom right, 12 from the map's edges: 56 x 56, radius 14,
  #FFFFFF, `location.fill` 24 pt #121412. Label "Recenter".

## 6. Parked screens

One `NavigationStack`: Home → Choose a route → Check notes. Driving and Finish replace the whole
window (`fullScreenCover` or a root switch, no swipe to dismiss). Landscape phones: content is centred, at most 640 wide, unless
stated.

### Home

`ground`. Large navigation title "Where to?". Trailing toolbar button `slider.horizontal.3`, label "Settings".

1. `.searchable`, always visible, prompt "Place or address". While typing: a plain list of
   `MKLocalSearchCompleter` results near the user, title (`.body` semibold) over subtitle (`.subheadline`, `soft`).
   Tapping one, or Search on the keyboard, starts planning. No matches: "No places found" / "Try adding a town."
2. "Or a winding loop from here": segmented picker `Short` `Medium` `Long`, Medium chosen at first and remembered.
   Under it the range (`.subheadline`, `soft`): "3 to 25 miles", "25 to 50 miles" or "50 to 75 miles". Main button "Find a loop".
3. "How corners are called": grade scale. Each column is a grade-coloured tile, radius 6: a 52 pt sign without its own background
   above the number (24 pt heavy), 6 above, 8 below. Signs are right-handers: 1 hairpin 178°, 2 105°, 3 80°, 4 58°, 5 40°, 6 26°.
   Under it "Tightest" at the left, "Gentlest" at the right. Secondary button "Try it on a demo road": starts the demo at once,
   with no location permission.

On a tall screen the third section sits at the bottom; otherwise the page scrolls. Landscape: sections 2 and 3 side by side, gap 32.

### Planning sheet

One sheet over Home for waiting and failure, so nothing jumps. Height 340 (`.height(340)`, or `.medium` at accessibility sizes),
drag indicator visible, `card`, padding 24. Centred column: symbol 48, title `.title2` bold, one sentence `.body` `soft`, buttons at the bottom.

| State | Symbol | Title | Text | Buttons |
| --- | --- | --- | --- | --- |
| Destination | `ProgressView` large | Finding the way | Comparing routes to {place}. | Cancel |
| Loop | `ProgressView` large | Looking for a winding loop | Comparing roads in four directions. This can take a few seconds. | Cancel |
| After 8 s | same | same | Still looking. Maps is taking longer than usual. | Cancel |
| No loop | `exclamationmark.triangle` | No good loop from here | Try another length, or start somewhere else. | Try again, Close |
| No route | `exclamationmark.triangle` | No road route there | Try a different place. | Close |
| Place not found | `exclamationmark.triangle` | Couldn't find that place | Try adding a town. | Close |
| Offline | `wifi.slash` | You're offline | Routes need a connection. The demo road works without one. | Try again, Close |
| Too many requests | `exclamationmark.triangle` | Maps is busy | Wait a minute, then try again. | Try again, Close |
| Other failure | `exclamationmark.triangle` | That didn't work | Something went wrong while planning the route. | Try again, Close |
| No position | `location.slash` | Can't find your position | Move somewhere with a clear view of the sky, then try again. | Try again, Close |
| Permission refused | `location.slash` | Location is off | Pace Notes needs your position to plan from here and to call corners on time. | Open Settings, Close |
| Precise location off | `location.slash` | Precise Location is off | Corner calls need your exact position. Turn on Precise Location in Settings. | Open Settings, Close |

"Cancel" is a secondary button. "Try again" and "Open Settings" are main buttons with "Close" plain beneath. Dragging the sheet away while
waiting cancels. On success the sheet closes and Choose a route is pushed. Announce the title to VoiceOver on every change.

Ask for location permission (When In Use) the first time a search result or "Find a loop" is chosen, never at launch.

### Choose a route

`card`. Inline title: the place, or "Medium loop". Top to bottom:

1. Map, overview, filling the space left, at least 200 high.
2. Key, 36 high: "Tightest", six 20-high grade tiles with numbers (15 pt heavy, radius 3, gap 2), "Gentlest".
3. One row per route, up to three, min height 68, separators full width: `circle` or `checkmark.circle.fill` at 26 pt, name (`.body` semibold), facts
   (`.subheadline`): `"2.3 mi, 5 min, 18 corners, 12 tight"`. Tight means `tightGrade <= 3`; muted corners are not counted. Selected row: `fill` background and
   facts in `ink`. Names: "Quickest", "Most winding", "Alternative"; for loops "Best loop", "Loop 2", "Loop 3". Tapping a row redraws the map.
4. Safety text, 12 above and below: "Notes are drafts read from the map. They can’t see grip, surface or traffic. Road laws apply."
5. "Check notes" (secondary) and "Start" (main), widths 1 : 1.4, gap 10.

If it does not fit, the rows scroll and 4 and 5 stay. Landscape: map and key on the left, the rest in a panel 46% wide, at least 320.

### Check notes

`card`. Inline title `"18 corners"`. Segmented filter: "All", "Tight, 1–3", "Changed". Then a plain list, rows min height 76:

- Left, 60 wide, `soft`: with "All", `link(previous, corner)`; with another filter, `miles(entry)`.
- Corner sign 60 x 60 on its grade colour, square corners.
- `line(corner)`, `.title3` semibold; under it in `.subheadline` `soft` "Changed" or "Not called" if so.
- `chevron.right`, `soft`. Column gap 12.
- With "All", no separator between a corner and the one it runs "into".
- Muted: sign at 35% opacity, text struck through.
- Empty: "No tight corners on this route." or "You haven’t changed any notes."

Tapping a row opens the editor.

### Edit a note

Large sheet, `card`, spacing 16. Changes apply at once; there is nothing to save.

1. `chevron.left`, title `line(corner)` (`.title2` bold) over `"0.4 mi from the start"`, `chevron.right`. They step through the corners in
   the current filter and disable at the ends. Labels "Previous corner", "Next corner".
2. Two tiles side by side, radius 12, gap 8, 96 pt drawings: the road drawing on #E3E3E8 captioned "The road"; the sign on its grade colour
   captioned "Your note". Ink #121412 in both, day and night.
3. Segmented: "Left", "Right".
4. "Grade, 1 is tightest": six buttons, 48 high, radius 8, gap 6, grade colours, number 20 pt heavy. Chosen: 3 pt `ink` outline, 2 pt outside.
   Choosing 3 to 6 also sets the shape to Curve.
5. Segmented: "Curve", "Square", "Hairpin".
6. "Remark, said after the note": text field, 80 characters at most, one line, placeholder "None". Chips under it, 44 high, capsule, `fill`:
   "crest", "bump", "narrow", "don’t cut", "junction". The chosen one is `ink` with `card` text; tapping it again clears the remark.
7. Switch "Call this corner".
8. Pinned at the bottom: "Reset to map" (plain, disabled if unchanged) and "Done" (main), widths 1 : 1.4.

Items 2 to 7 scroll. Landscape: item 2 on the left third, the rest beside it.

### Settings

Sheet with a grouped `Form` on `ground`, inline title "Settings", "Done" at the top right.

- "Wording": segmented "“Left 3”", "“Left medium”". Footer "1 is the tightest corner, 6 the gentlest."
- Switch "Speak the notes". Switch "Prefer winding routes", footer "Picks the route with more bends when there is a choice."

Defaults: numeric wording, both switches on.

### Finish

`card`, no navigation bar, scrolls. Section gap 32.

1. "Finish", or "Drive ended" if stopped early (`.body`, `soft`); route name (`.largeTitle` bold); `"2.3 mi in 4:34"` (`.title3`, `soft`).
2. Corners called: 120 pt heavy number, then "corners called" (`.title2` bold) on the same baseline. If fewer than the route has: "of 18 corners called".
   One: "corner called".
3. "Corners on this route": six bars in grade colours, gap 4, tallest 140, heights in proportion, count above each, a 2 pt `ink` rule, grade
   numbers (`.body` heavy), then "Tightest" and "Gentlest". VoiceOver reads each as "Grade 1, 4 corners".
4. Pinned at the bottom: "Fix notes" and "Share recording" (secondary, side by side), then "Done" (main).

"Fix notes" opens Check notes for that route; leave it out after the demo. "Share recording" opens the share sheet with the JSON file; leave it
out if there is nothing worth saving. "Done" goes Home. No top speed and no comparison with other drives: this is not a race.
Landscape: 1 and 2 on the left, 3 on the right.

## 7. Drive

Always dark: `.preferredColorScheme(.dark)`, `driveGround`, light status bar. The screen stays awake. No navigation bar, no gestures except on the map.
Let `W`, `H` be the full window; `top`, `bottom`, `left`, `right` the safe area insets.

### Portrait

Top to bottom, edge to edge, starting below `top`:

| Part | Height | 393 x 852 |
| --- | --- | --- |
| Sign block | `S = min(0.54 W, 0.28 H, 230)` | 212 |
| Distance band | `clamp(0.108 H, 72, 98)` | 92 |
| Countdown bar | 8 | 8 |
| After that | `clamp(0.094 H, 64, 84)` | 80 |
| Map | what is left | 291 |
| Controls | 8 + 68 + 8, less the last 8 when `bottom` > 0, plus `bottom` | 110 |

- **Sign block:** filled with the grade colour, ink #121412. `CornerSign` S x S at the left. In the remaining width `R = W - S`, centred, `mark(corner)`, heavy:
  a number at `min(0.98 S, 1.15 R)`; `"5›3"` at `0.5 R`, tracking -4%; a word at `0.24 R`, tracking -2%. One line, `minimumScaleFactor(0.7)`.
- **Distance band:** 16 side margins. Distance to the corner's entry at 0.78 of the band's height, heavy, white, with the unit 24 pt semibold after it. Under 5 m, or while
  in the corner: "Now". At the right, `rest(corner)`: 26 pt bold, right-aligned, two lines at most, truncated. The distance never shrinks for it.
- **Countdown bar:** `driveTrack` with a grade-coloured bar from the left, width `min(1, distance / 300)`.
- **After that:** three equal cells, 1 pt `driveLine` between and below. Sign 52 (46 when W < 390) on its grade colour, 8 gap, then `link(previous, corner)` (16 pt) over
  `numberMark(corner)` (32 pt heavy, grade colour). These distances are fixed; they do not count down. Fewer corners: empty cells.
- Muted corners never appear.
- **Night:** when the system is in dark appearance, the sign block and small signs swap to `driveGround` with a border (4 pt, small signs 2 pt) and ink in
  the grade colour. Read the system appearance from outside the forced dark scheme.
- **No more corners:** the sign block, band and bar become one block of the same total height: "No more corners" (26 pt bold) over the distance to the finish, unit "m to finish"
  or "mi to finish". The row below stays, empty.

### Controls

`driveLine` 1 pt on top. Three columns, `1fr 78 1fr`, gap 8, 8 side margins:

- **Stop:** `driveButton`, radius 14, 68 high, 20 pt bold; a 20 pt `red` square, radius 3, with a 2 pt white outline, then "Stop".
- **Speed:** 28 pt bold number over "mph" (14 pt, `driveSoft`). In the demo, "mph, demo".
- **Voice:** `speaker.wave.2.fill` "Voice", or `speaker.slash.fill` "Muted". It changes the same setting as "Speak the notes". VoiceOver: "Voice", value "On" or "Off".

**Stop** swaps the whole bar for "Keep going" (`driveButton`, on the left where Stop was) and "End drive" (`red`), half each. A double tap or a bump
therefore changes nothing. It swaps back after 6 seconds. Notes keep running meanwhile. Light haptic on Stop, none elsewhere.

### When notes are paused

For every status but `on`, one block replaces the sign block, band, bar and "After that", at exactly their total height, so the map never moves. It fills up
behind the status bar. Padding 24, left-aligned, centred vertically, gap 16: symbol 112, title 56 pt heavy (`minimumScaleFactor(0.6)`, two lines), detail `.title2`.

| Status | Background, ink | Symbol | Title | Detail |
| --- | --- | --- | --- | --- |
| `waiting` | `driveGround`, white | target | Waiting for GPS | Notes start once your position is known. |
| `locating` | `driveGround`, white | target | Finding your place | Notes start once it’s clear where you are on the route. |
| `weak-gps` | `driveGround`, white | target | Weak GPS | Notes are paused until the signal improves. |
| `off` | `yellow`, #121412 | fork | Off route | Notes are paused. Rejoin the line on the map. |
| `wrong-way` | `red`, white | U-turn | Wrong way | Notes are paused. You’re going back along the route. |
| `finished` | `driveGround`, white | flag | Finish | End of the route. |

Symbols: target is two circles, radii 42 and 16 in a 100 box, stroke 10; fork `arrow.triangle.branch`; U-turn `arrow.uturn.down`; flag `flag.checkered`. SF Symbols heavy, fitted to 112.
Announce the title and detail to VoiceOver on change. If permission is withdrawn during a drive, end it and show the Location is off sheet over Home.

### Landscape

Two columns: board `0.54 W`, map side `0.46 W`, 1 pt `driveLine` between.

- **Board**, full height, colours running to the screen edges with content inset by `left`: sign block (what is left, 207 at 852 x 393), distance band `0.21 H`, bar 8, After that `0.19 H`,
  then `bottom`. `S = min(0.5 (0.54 W - left), 0.52 H)`; `R` is the rest of the board. Distance at 0.8 of the band's height.
- **Map side:** map, then the controls with `right` and `bottom` insets, middle column 72, 18 pt labels. Below 700 wide show only the Stop square and the speaker, keeping their labels for VoiceOver.
- Paused block: fills the board, symbol 88, title 48.

### Motion

Values change without animation, except the countdown bar (linear, 0.1 s) and the map camera. A new corner replaces the last at once. With Reduce Motion
the camera steps with each position fix instead of gliding.

## 8. System wording

- `NSLocationWhenInUseUsageDescription`: "Pace Notes uses your position to plan routes from here and to call each corner before you reach it."
- App name "Pace Notes". Demo route name "Demo stage".
- Shared file: `drive-YYYY-MM-DD-HH-mm.json`.
- Corrections cannot be stored: alert "Couldn’t save your change", "Your notes will be lost when the app closes.", button "OK".
