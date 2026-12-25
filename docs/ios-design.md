# iPhone design

How the SwiftUI app looks and what it says. Data names (`Corner`, `Route`, `status`) are those in
`architecture.md`. Sizes are points.

- iOS 17 or later, iPhone only, any way up, on ordinary iPhones and on the iPhone Duo, closed, open
  or bent.
- Parked screens use system navigation, sheets, lists and controls. The drive screen, the signs, the
  grade scale and the road from the side are drawn by the app.
- Nothing may state or imply a safe speed, grip or hazard. "Crest" is the shape of the road, so it
  is allowed.
- Nothing is said twice on a screen, and nothing moves while driving.

## 1. Colour

`Shared/Colors.swift` holds them. "Night" is dark appearance. Drive and grade colours are the same day
and night.

| Name | Day | Night | Use |
| --- | --- | --- | --- |
| `ground` | #F2F2F7 | #000000 | Home, Settings, the list beside the editor |
| `card` | #FFFFFF | #1C1C1E | Route, Check notes, editor, Finish, sheets |
| `ink` | #121412 | #FFFFFF | Text, icons, app tint |
| `soft` | #5C5C61 | #AEAEB2 | Secondary text |
| `line` | #C6C6C8 | #38383A | Thin lines |
| `fill` | #E3E3E8 | #2C2C2E | Secondary buttons, fields, chips, the chosen row, "The road", the hill from the side |
| `coal` | #121412 | same | The drive screen; ink on yellow and on grades |
| `signal` | #FFD500 | same | The one main button of a screen; "Off route" |
| `guide` | #0A623D | same | Turns and the finish, with white on it |
| `guideNight` | #5FCF92 | same | The same on `coal` |
| `danger` | #E02B20 | same | The stop square, "End drive", "Wrong way" |
| `driveLine`, `driveButton` | #4B524B, #2A2F2A | same | Lines and buttons while driving |
| `driveSoft`, `driveTrack` | #A9B0A9, #363C36 | same | "mph"; the empty part of the countdown |

| Grade | 1 | 2 | 3 | 4 | 5 | 6 |
| --- | --- | --- | --- | --- | --- | --- |
| | #FF6257 | #FF8F3A | #FFCE3D | #ECF3BD | #93D7F2 | #5F9FF2 |

- A corner has the colour of its `tightGrade`, not of its `grade`. Colour never appears without a
  number, word or arrow that says the same. The strip of corners under the road from the side has
  the key to its colours below it.
- A crest has no grade, so it has no colour: `ink`, or white on a dark tile.
- Turns are green, like road signs, and never a grade's colour. Every grade colour and `guide` has a
  contrast of at least 7:1 with what is on it, or CarPlay would not use it.
- Grade colours are never text on a light background. Switches are the system's green.

## 2. Type and room

System font. Parked screens use text styles and follow Dynamic Type; nothing with text has a fixed
height. The big numbers (grades, corners called) and text inside a picture have fixed or capped
sizes. The drive screen has fixed sizes that come from the window; its notes are 22 or larger,
unless a long one has to shrink to fit.

`Room` (in the environment) says what the window has room for:

| | `isBig`: the short side is 600 or more, an open Duo | Smaller |
| --- | --- | --- |
| `isWide`: wider than high | Two halves that meet at the fold | Two halves, or one column if the text is very large |
| Higher than wide | The picture above the fold, the rest below | One column |

- `Halves` puts two things side by side. `GeometryProxy.fold` is where a Duo bends; it is also there
  while the phone is flat, so that bending it moves nothing.
- Lines, coloured rows and pictures stop before the column that holds the clock and the back button.
- With very large text (`isAccessibilitySize`) a whole page scrolls and only its main button stays
  put. Things side by side stack, and the loop length becomes a menu.
- The keyboard never covers the field being typed in; what is around it makes way.

## 3. Shared parts

- Margin 16. Main button: 56 high, radius 14, `signal`. Secondary: 50 high, `fill`. Plain: 44 high.
  Pressed 0.7, disabled 0.35. Every target is at least 44 x 44.
- **Grade scale:** six tiles in grade colours, each a right-hand sign over its number. Touching one
  says it. Below: "Tightest", "Touch to hear", "Gentlest".
- **Words:** six examples with what they mean ("Left 4 long": "It goes on for a while."). Touching
  one says it.
- A speaker symbol marks everything that is heard when touched.

**Distances.** Along the road, `roundMetres`: to 10 m below 100 m, else to 50 m. The voice, the
drive screen and Check notes all use it. From 975 m, `roadText` gives miles: "0.6 mi". Trips are in
miles, with one decimal below 100: "2.3 mi". Never kilometres. `linkText` is the road from the last
note to this one: "into" up to 20 m, else the distance. Durations are "5 min" and "1 h 05"; the time
of a drive is "4:34".

**A corner in few words.** `mark` is what the big sign says: "Hairpin", "Square", "5›3" when it
tightens, else the grade. `numberMark` is the same without words. `line` is the whole note, as
spoken: "Left 5 tightens 3 long over crest". `rest` is what the big sign leaves out: "long". It is the
same for both wordings: only the voice and `line` say "gentle tightens to medium".

## 4. The corner sign

`Sign(corner)` in the core works it out and `CornerSign` draws it, in one colour, in a square. You
arrive from the bottom at the ball and leave by the arrow. In local units (y down, turn centre side
= the way it turns):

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

Fit to a 100 x 100 box: margin 17, `scale = 66 / max(width, height, 1)` of the points' bounds, both
axes alike, bounds centred on (50, 50). Then, in box units:

- `end` = last point; `before` = the latest point more than 6 from `end`; `a` = the angle from
  `before` to `end`.
- **Road:** polyline through all points, but the last moved back 6 along `a`. Stroke 11, round
  joins, butt caps.
- **Ball:** circle radius 9 at the first point.
- **Arrowhead:** filled triangle at `end`, `at(f, c) = end + f(cos a, sin a) + c(-sin a, cos a)`:
  `at(12, 0)`, `at(-10, 16)`, `at(-10, -16)`.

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

**The real road** (editor, "The road") is drawn the same way, from the path 30 m before the corner
to 30 m after it, turned so that the car arrives from below.

**A turn's sign** is drawn like a corner's, by the angle of the turn, with the roads not taken as faint
stubs. On a roundabout the arrow goes round the ring. The finish is a chequered flag.

**A turn in words.** `mark` is what the big sign says: "Left", "Keep right", "2nd exit"; `shortMark` one
word of it for a small sign. The road's name stands beside it and is not spoken.

**A crest's sign** is `CrestMark`: the road going over a hump. It stands beside the word
"crest" where there is room for one; otherwise beside a corner's number, on a map tile, or over the
hill in the road from the side.

## 5. Map

Apple's map, flat and muted, without points of interest, traffic, compass or tilt. Apple's marks at
the bottom left stay clear: a tile that would cover them moves up.

| | Whole route | Following the car |
| --- | --- | --- |
| Appearance | The system's | Always dark, under a `coal` veil of 40%, at night 60% |
| Road | White 7 wide, on `coal` 11 wide | White, at night #9AA19A, 14 wide, on `coal` 20 wide |
| Corners, entry to exit | Grade colour, as wide as the road | The same |
| Corner tile | 26, number 15 | 40, number 27 |
| Crest tile, dark with a white edge | 28 x 20 | 46 x 32 |

- Whole route: tiles that would overlap give way, a gentler corner to a tighter one, a crest to any
  corner. The app works this out itself, as MapKit does not do it in every layout. Notes that are
  turned off are not on the map. Start is a white dot, the finish a chequered square.
- Following: heading up, the car 70% of the way down, 14 seconds of road ahead of it but at least
  250 m and at most 900 m. Only the next notes have tiles. Each stays until its corner is passed; if
  two overlap, the nearer is on top. A tile at the edge moves in rather than being cut.
- The car is a white arrow while its place on the route is known. Otherwise it is a dot in a dashed
  circle as wide as the GPS error.
- Once the map is moved by hand it stays there until "Recenter", at its bottom right. With Reduce
  Motion the map steps from fix to fix.

## 6. Parked screens

Home leads to Route, Check notes and Settings in one `NavigationStack`. Driving and Finish replace
all of it.

### Home

Title "Where to?", button "Settings".

1. "Place or address", with matches from MapKit while typing. None: "No places found", "Try adding a
   town." If the search fails, the planning sheet's words for it stand there, such as "You’re offline".
2. "Or a winding loop from here": Short, Medium or Long, the range in miles, and the main button
   "Find a loop".
3. "How corners are called": the grade scale, and the words.
4. "Try a demo road" starts at once, without asking for the position.

The words are on the page, except on a small upright phone. That has "All the words", which opens
them in a sheet. Wide: 1, 2 and 4 on the left, 3 on the right.

### Planning sheet

One sheet over Home, 340 high, for waiting and for what went wrong. Waiting has "Cancel", and so has
dragging it away. After 8 seconds: "Still looking. Maps is taking longer than usual."

| Title | Text | Main button |
| --- | --- | --- |
| Finding the way | Comparing routes to {place}. | |
| Looking for a winding loop | Comparing roads in four directions. This can take a few seconds. | |
| No good loop from here | Try another length, or start somewhere else. | Try again |
| No road route there | Try a different place. | |
| Couldn’t find that place | Try adding a town. | |
| You’re already there | Pick somewhere further away. | |
| That’s too far away | Pick somewhere within 300 miles. | |
| You’re offline | Routes need a connection. The demo road works without one. | Try again |
| Maps is busy | Wait a minute, then try again. | Try again |
| That didn’t work | Something went wrong while planning the route. | Try again |
| Can’t find your position | Move somewhere with a clear view of the sky, then try again. | Try again |
| Location is off | Pace Notes needs your position to plan from here and to call corners on time. | Open Settings |
| Precise Location is off | Corner calls need your exact position. Turn on Precise Location in Settings. | Open Settings |

What went wrong always has "Close". The app asks for the position when a place or a loop is first
chosen, never at launch.

### Route

- **The road:** the map; the road from the side, if the window is high enough; the key to the
  colours. The side view has the height of the ground, a mark over each crest, and a strip with
  every corner in its colour. It always spans at least 60 m of height, so that a flat road looks
  flat. Without heights it says why: "Looking for crests", "Crests: waiting for a connection" or
  "Crests: no heights for this road". Where there is no side view, the selected route says it in place
  of its crests.
- **The choices:** up to three routes with "2.3 mi, 5 min, 18 corners, 12 tight, 3 crests". Tight is
  grade 1 to 3. Names: "Quickest", "Most winding", "Alternative"; "Best loop", "Loop 2", "Loop 3".
- **The first notes,** as many as fit: "First, in 200 m", then "Then, after 100 m" or "Straight
  after". "Hear it" says the first. With the voice off it reads "Voice is off", and turns it on.
- "Notes are drafts read from the map. They can’t see grip, surface or traffic. Road laws apply."
  Then "Check notes" and "Start". Start never waits for crests. The search goes on during the drive, for
  "Fix notes" after it; the drive itself keeps the notes it began with.

### Check notes

Title "18 corners, 3 crests". Filter: "All", "Tight, 1–3", "Changed". A row has the road leading to
it (with a filter, its distance from the start), its sign, its line, and "Changed" or "Not called".
Rows that run "into" each other have no line between them. A crest has a switch in its row, "Call
this crest", unless it is in a corner. If it is, it is part of that corner's note.

### Editor

A sheet, or the right half of an open Duo beside the list. Changes apply at once.

- The note, its place, and arrows to the corners before and after it. The arrows stand beside the
  title. On an open Duo that is under the navigation bar, which takes the touches, and very large text
  needs the room: there they stand beside the two drawings.
- "The road" as it is, beside "Your note" as it will be called. Touching the second says it.
- Left or right; grade; curve, square or hairpin; a remark of up to 80 characters, with five to pick
  from. Touching a grade also says the new note. Choosing grade 3 to 6 makes it a curve.
- "Call this corner", and "Call its crest" if there is a crest in it.
- "Reset to map", "Done".

### Settings

- **Voice:** "Speak the notes". "Hear George" says an example at the volume of a drive. Below: where
  his voice comes from, and that a note with a typed remark is read by the iPhone's own voice.
- **Wording:** "Left 3" or "Left medium".
- **Routes:** "Prefer winding routes". "Find crests", on by default. The text below it says exactly
  what is sent and to whom: the route that is selected, without its first and last 300 metres, to
  the US Geological Survey. Turned off, nothing is sent. Change that text whenever `Heights.swift`
  changes what it sends.

### Finish

"Finish", or "Drive ended"; the route, its length and time; the corners called, as a big number ("of
20 corners called" if some were missed); a bar for each grade. The bars get lower rather than push
anything off the page. An open Duo adds the map over a whole half. "Fix notes", "Share recording",
"Done". After the demo there is nothing to fix, and "Done" is "Choose a real road". No speeds and no
comparisons: this is not a race. "Fix notes" is Check notes over the whole screen, closed by a check
mark where Back would be.

## 7. Drive

Always dark, the screen stays awake, and nothing moves but the numbers and the map. `DriveLayout`
works out every size from the window alone.

- **Upright:** the board above the map, the controls in a row at the bottom.
- **Wide:** the board on the left, the map beside it, the controls in a column at the right.
- **iPhone Duo:** closed and upright, too, the controls stand at the right, under the clock. Open,
  board and map meet at the fold.

**The board,** from the top:

1. The next corner or turn: its arrow and `mark` in `coal`, on its colour, a turn's in white on `guide`. The colour does not run behind
   the clock.
2. The distance to it, as large as fits; "Now" below 5 m. Beside it the rest of the note, and "over
   crest" or "after crest" with the crest's sign until that is passed.
3. The countdown: a bar in the corner's colour that shrinks over the last 300 m.
4. The corners after it, two or three side by side: the road between, the sign, the number. Where
   there is room they are a list, each with the rest of its note. These distances do not count down.

After the last corner and turn: the finish, and the distance to it. Without directions for the route, "No more
corners" stands in its place.

**At night** (the system's appearance, asked of the screen in use) colour and ink change places:
signs are in the grade's colour on `coal`, without frames, and the map is dimmed further.

**Controls:** the speed; "Voice" or "Muted", which is the same setting as "Speak the notes"; and
"Stop". Stop asks first: for 6 seconds "Keep going" takes its place and "End drive" that of the
voice, so that a double tap changes nothing. Notes go on meanwhile.

**When notes are paused** a message fills the board, exactly, so that the map stays where it is.

| `status` | Colour | Title | Text |
| --- | --- | --- | --- |
| `waiting` | `coal` | Waiting for GPS | Notes start once your position is known. |
| `locating`, before setting off | `coal` | Set off | Follow the line on the map. Notes start as you join it. |
| `locating` | `coal` | Finding your place | Notes start once it’s clear where you are on the route. |
| `weakGPS` | `coal` | Weak GPS | Notes are paused until the signal improves. |
| `off` | `signal` | Off route | Rejoin the line on the map, or take a new route. |
| `wrongWay` | `danger` | Wrong way | Notes are paused. The route goes the other way. |
| either, while looking for another way | `signal` | Finding a way | Looking for another way from here. |
| `finished` | `coal` | Finish | End of the route. |

Until the car has set off, the first corner is shown below the message. VoiceOver reads the message
when it changes.

Below "Off route" and "Wrong way" is a big button, "Reroute", in `coal`. If no other way was found the text says why:
"Maps is busy.", "No signal to look for another way." or "No other way found yet.", then "Trying again soon."
When there is another way, "new route" is said and the notes go on along it.

### In the car

On CarPlay, the map is the app's and all else is Apple's, so it looks like the car's other apps.

- **Before a drive:** the map where the car is, "Find a loop" (a list of the three lengths) and "Search". Waiting
  and what went wrong are alerts with the planning sheet's words. A plan shows Apple's card with the routes to
  choose from, each with its miles, time and corners, and "Start". The demo is started on the phone.
- **Driving:** the map as on the phone, by the car's own day or night. The next two notes are cards: the sign, on its
  colour, and its line; a turn's with the road's name. Pauses have the titles above. "End" asks first;
  "Mute" is "Speak the notes". Off the route the buttons stay, with "Reroute" beside "End".
- **Over another app** only turns are shown. Corners come too often, and are spoken.
- **At the end:** "Finish. 18 corners called.", or "Drive ended." The rest is on the phone.
- No speed, and nothing else that Apple does not allow on the map.

### Outside the app

The live display, always on `coal`. The number is the largest thing on it, as on the board.

| Where | Shows |
| --- | --- |
| Lock Screen | The next note: sign, `mark` in its colour, `rest`, crest, distance; a turn's road in place of its `mark`. The note after it, small. The bar for the last 300 m |
| CarPlay's Dashboard, a watch | Sign, `shortMark`, distance; the note after it if it is wide enough |
| Dynamic Island | Arrow and number, distance. On a closed Duo it is upright: the number is under the arrow, the unit under the distance. Held open, the Lock Screen's picture, lower |

Dimmed, signs are drawn as at night. Pauses have the titles above. If the app has sent nothing for 25 s: "Open Pace
Notes".

## 8. Voice

- George says the notes from recordings in the app: the voice bm_george of Kokoro-82M (Apache 2.0),
  made by `scripts/voice`. If any word of a phrase has no recording, as in a typed remark, the
  iPhone's own voice says all of it.
- A new phrase always replaces the one being said. A voice that sticks is given up after half as
  long again as the phrase should take, plus 1.5 seconds.
- Music gets quieter while he speaks, and is given its volume back 1.2 seconds after the last word.
  Podcasts pause.
- "Notes ready" is said before a drive, which also shows that the voice works.
- What is touched to be heard is said even when the notes are off.

## 9. Looking at it

In a debug build, `-show` opens a screen on the demo road, with invented crests: `home`, `words`,
`failed`, `route`, `route-offline`, `notes`, `edit`, `settings`, `finish`, `drive`, `drive-ready`,
or `drive-1560`, held still at that many metres. To that last one can be added `-waiting`, `-lost`,
`-weak`, `-off`, `-wrong`, `-finish` or `-wide`. `live` shows the live display in all its sizes. `car`, `car-home`, `car-route` and `car-1560` sketch the car's
screen: the map is real, the cards are not Apple's but show what Apple was given. `-as 393x852` draws the app at another phone's
size, on an open Duo. Look at each screen closed, open, turned, bent, by day, at night and at the
largest text size.
