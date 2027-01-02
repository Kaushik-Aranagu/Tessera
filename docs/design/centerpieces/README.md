# 407 Centerpieces: the eight keystones, reworked

Kaushik picked "All eight" on December 29, 2026 (1:12 PM PST), after trying the page. This replaces the October keystones where the two differ.

- Live page: https://claude.ai/artifact/7CooJeYmYjoTCBCiH7KPaA
- Source: `board/` in this folder. `keys.js` holds the eight pieces and `phone.js` holds the landing, room changes, doors and rows. Serve the folder (`python3 -m http.server`) and open `#deck`, `#watch` and so on. Where this sheet and the source differ, the source wins.
- Everything in the board is sample data.

## Newer than this page (these win)

- **Each app has its own world: a place or an object that feels alive, never a creature or a character** (Kaushik, January 1, 2027, 4:04 PM PST: "I don't want it to actually have like a life... an environment or something which is alive. Any object"). Expressive and fun to touch first. It shows when something happens, when something changes and when he touches it with a purpose (4:25 PM). It is useful, and understood without a caption (4:27 PM). One subject, never the whole day
- **A centerpiece is a small living place** (Kaushik, January 1, 2027, 3:40 PM PST: "create like whole scene, which give life to every centerpiece is the whole idea"). What it shows is never untrue, and may be the weather, the hour, a special day or what he has done. Few things, and those clear: too much was wrong on December 31, and too faded was wrong on January 1. Rules and one idea for each room, not agreed: [scenes.md](scenes.md)
- **It never repeats the page's own words** (December 31, 12:03 AM). On an opened note the title takes its place
- **The Watch's meadow is out** (December 31, 1:21 AM): no flowers, grass or garden anywhere. The harbor, the dominoes and the music box are out too (January 1, 3:51 PM). The section below describes what the app still has
- **Landings wait** for the new layout, and nothing here is built before his yes

## What does not change

The slot (354 x 182 at 24, 196), the bands, the room names, the doors dial, the foot, Tess and every Look rule. Money is never red or green. No streaks. Undo stays 10 s ("Reversed" in the Purse).

## Rules for all eight

1. **Contract.** In code: `DesignSystem/Keystone/` (`KeystonePiece`, `KeystoneClock`, `KeystoneStage`, `KeystoneSpring`). Each piece is a class its room's driver owns. It takes `down`, `move`, `up` in slot points, `point(id)` when a row below is touched, `act()` from the foot and `arrive()`. The shell plays the leaving. It gives back one caption line (`line`, shown through the driver's `keystoneLine`) and one haptic cue. It never reads another section.
2. **Say it once.** The keystone, needs, widget and door summary never repeat the same fact. Today's Deck gives the 6:30 workout three times.
3. **One drawing.** Use one `Canvas` per piece (the Bridge: one small image scaled up without smoothing, or one shader). No blur, no live shadow, no per-element views.
4. **Clock.** Full rate while touched or settling, 30 a second when only ambient motion is left, paused when off screen, in the background, or when nothing in the piece moves by itself (Deck, Galley). Low Power: no ambient motion. A piece never saves while it moves: saving loads the room again on the thread that draws. It saves once at rest, and `flush()` saves at once when he taps the foot, opens a page or leaves.
5. **Reduce Motion.** Values jump to their end, with no ambient motion, no rain and no falling pieces. Every touch still works.
6. **VoiceOver.** The piece is a container with one element per thing in it (lift, ticket, routine, note, entry). Every drag has an accessibility action, such as "5 pounds more", "Mark done", "Next hour".
7. **Haptics.** One light tick per step (5 lb, a ticket, a word, an hour, a day, a thread). A medium one for a finish: a torn ticket or a watered flower.
8. **Budget.** Drawing stays under 4 ms a frame on his phone, measured in a Release build. If a piece misses it, cut its count (blades, beads, cells) before its touch.

Springs below are stiffness / damping at mass 1.

## Deck: tonight's bar (replaces the blackboard on the landing and door pages)

- Bar on the bare page, center line y 92 in the slot, sleeves running off both edges with a 24 pt fade. Number: Outfit 200, 74 pt, unit 22. Lift name: Figtree 700, 21. Plates a side: 14, ink 2.
- Plates, height x width: 45 154x20 room blue, 35 136x17 gold, 25 112x14 green, 10 82x10, 5 60x8, 2.5 46x6 in warm grays. Loaded biggest first on a 45 lb bar.
- Drag up or down: the next weight he can load for each 16 pt (5 lb in a pound gym), 45 to 405. A fast drag covers more, as in the workout. Changed plates slide on or off (150 / 17). Bend rises with the load and wobbles after a change (210 / 7.5).
- Drag across past 46 pt: next or previous lift. Short of that it springs back.
- Caption: "5 more than last time", "Same as last time".
- A changed weight is a plan edit for tonight, with Undo. The board leaves this out.
- **From Core:** `TrainingLedger.tonightLifts(of:unit:)` and `PickTonightWeight`. In kilograms, kilogram plates. A plan the plates can't make exactly keeps its own number, with the nearest plates and "175 on the bar" under the name.
- **Not a bar.** Dumbbells: two heads that grow with the weight. Machines and cables: a stack on each side, with the pin's weights hanging clear. Pull-ups, dips and bands: a bare bar, the number is the reps, and up and down only bends it.
- **No lifts tonight.** The bare bar with two lines: "Rest today" and "Push A is next", "Push A done", "No plan yet", or "Private workout". No number.
- Tap: the lift's page. On a lift's page the bar turns to that lift. Once the workout has started the weight can't be dragged.
- The blackboard stays as the workout screen. The slot-to-full-screen move (330) now starts from the bar.

### In the live workout (sheet 413)

`Features/Home/DeckBar/DeckBarOnSlate.swift` draws the same bar on the slate, without its number and words. The workout screen owns its own `DeckBar(rollsIn: false)`, because a piece has one clock and can't stand in two stages.

- `show(DeckBarFacts(lifts: [lift]), focus: nil)`: the lift he is on. The next one comes in from the right.
- `put(_ weight:, side:)`: the weight as soon as it is known. It is never saved by the bar and plays no haptic. Without `side`, the plates of the nearest weight he can load.
- `lean(_:)`: his voice, 0 to 1. 0 lets go. Nothing under Reduce Motion.
- `act()`: a set landed.
- `size` is 0.7, and can be animated. At 1, with the bar's line at y 288 on the screen, it lies on the Deck's own bar: the start of the opening move.
- `KeystoneStage(standsAlone: false)` is what turns off touches, haptics and words. Another room's piece can use it the same way.

**One weight.** The bar, the doors, the opening line and the Deck's pages all read tonight's weights from `TrainingWallFacts.tonight`.

## Watch: the meadow (replaces the woodland)

- 520 blades in four greens (four fills), rooted at y 152 to 165, melting into the page at the foot. No sky and no frame.
- One flower for each routine, with its name under it (14 pt, 500; the touched one 700; thirsty in wine). Five kinds of flower: daisy, marigold, lavender, star, poppy. Open = done today, bud = still to come, drooping and pale = thirsty. Height comes from times done in all.
- Touch: grass within about 30 pt bends away (70 / 6.5). Hold 0.6 s on a flower: drops fall and it opens (26 / 6), with Undo.
- The moth rests on whatever is next and flies there when that changes.
- More than five routines: show the five nearest in time. The rest are behind the doors. Fewer than five: spread them evenly. None: grass only, and the caption "Plant the first one".
- Private routines show as "Private".

## Purse: pull the line (replaces the small chart)

- From payday to payday. The past is a filled shape, the rest of the period is the same shape at about a third of the strength. No axes and no tick marks. Words only: Payday, today, the end date.
- Big number, top right: Outfit 200, 58, "about" at 15. It is what is left on the last day. If it goes under zero: slate, "short by about".
- Drag down from anywhere: try a spend, 10 at a time up to 600. Drag up: money coming in, up to 400. The old line stays as a hairline. Let go and it springs back (150 / 11) with a wobble (320 / 6). **Nothing is saved.**
- Drag across: read any day.
- Bills are drops on their dates. The forecast must be Core's `MoneyPlan`, the same one "Closes at" uses (Purse must 1 in the build check).
- Categories and indices move behind the Kinds door.

## Bridge: the evening in the mosaic

- Every earlier mosaic feature stays: moods, scenes, weather, pixel signs, lending pixels, arrival. This adds hours on top.
- Drag across: 1 pt is 0.042 h, from now to tomorrow morning. The sky, sun or moon, rain and the one thing below move to that hour. It goes back to now 2.6 s after he lets go (60 / 15).
- Houses with one lit window for each thing still ahead tonight, up to four. A window goes dark when its thing is over or done.
- Edges: the picture warms toward the horizon color, then toward the page, over about 12 cells. No blur.
- **As built** (`Features/Home/Mosaic/Evening/`): the evening is a new first face of the mosaic, with its own switch, so Now, Gallery, Weather and Workout stay as they were. From now, a drag to the right moves the hours and a drag to the left turns to the next face, as before. Away from now, both ways move the hours. The other faces still turn in by themselves, after 15 to 20 s on the evening. The board's news no longer pushes the evening aside; a workout still does.
- Its line stands in the Caption place, empty until now on the Bridge: "9 pm, one thing still ahead". The one thing below shows that hour's thing, and a swipe there goes back to now.
- It ends at 9 am or 18 hours ahead, the same as the Lookout. Rain is the Lookout's own forecast; a sample's rain is never drawn over his own day. Tapping "Sunset" on the board moves the picture to sunset.
- VoiceOver: a swipe up or down moves an hour, and "Next picture" turns the face.

## Galley: tickets with weight

- Up to four tickets. The touched one takes 2.35 shares and the others 1 (130 / 18). A narrow ticket shows its name, one number and a word. A wide one adds its lines. No page counts.
- Dragging along the rail swings the tickets (62 / 3.4). A ticket pulled down past 80 pt of finger travel tears off and falls. That marks it done, with Undo. The last ticket can't be torn.
- Text on a wide ticket: 14 pt lines, 16 apart, up to five.

## Log: the wall leans

- Same words, type, colors, packing and sizes as today. The row under the thumb grows up to 1.95 times and the word up to 1.5 times. The rest squeeze to keep every edge exact. Words are stretched drawings, never laid out again.
- The others fade to 72%. The caption shows the note's first line. A tap still opens the note.
- A new note drops in while its row makes room (90 / 11).
- Private notes never appear on the wall.

## Lookout: the night across the glass

- The panel goes. The whole slot is the glass. Keep the real sky photos and cross-fade them by the hour. The board draws a stand-in sky.
- Degrees: Outfit 200, 96. One temperature line across the slot, with rain hanging under the hours that have it.
- Drag across: 1 pt is 0.05 h, now to 9 am (90 / 18). It goes back to now after 3 s.
- **As built** (`Features/Weather/Glass/`): the photographs are graded by the hour so light words always read over them. Drops leave the glass only while it rains.
- Up to 150 beads gather with the chance of rain, stamped from ready-made images. The finger clears them within 34 pt.
- White text must keep 4.5 to 1 over every photo. Darken the photo's foot where it doesn't.

## Chart room: the cloth

- One thread for each entry. Width comes from the number, color from the pick, gap from the days between. No number: equal widths. No pick: the room color.
- A thread whose thing is still open (a book still out) has a loose end.
- Slide: threads part and ripple, and the caption reads that entry.
- A new entry weaves in from top to bottom in 1.1 s.
- Up to four entries: keep the big number from sheet 397. From five on: the cloth. Show the newest 30 at most.

## Rulings (December 29)

**Purse**
- P1. Draw the calendar month with `MoneyPlan`'s forecast. The line starts on the first day with money in, and that date is the left word, not "Payday". The end always equals "Closes at" (Core's `PurseLine.end`). Paydays can come later.
- P2. No money in logged this month (`PurseLine` is nil): no line, and "Log your pay to see the line".
- P3. Only the next bill gets a word. A private bill is a drop with no name.
- A tried spend changes only what is drawn: Core's `end` minus the amount.

**Galley**
- G1. Tonight's meal, to get, the leftover nearest its day, dishes. Leave out the empty ones.
- G2. Tearing marks it cooked, bought, eaten or washed, with one Undo that restores everything, stock included. If any part can't be undone, that ticket opens instead of tearing.
- G3. A tap on the wide ticket opens it, a tap on a narrow one widens it. Swipe up is gone.
- G4. No tickets: the bare rail and one caption line. The last ticket can't be torn.

**Watch**
- W1. The flower's kind is fixed by the routine's id. Height is 84 to 134 pt by growth stage.
- W2. Places stay fixed for the day, ordered by usual time.
- W3. The first tap shows its caption, the second opens its page. Paused or not due today: a closed bud, upright, never drooping.
- W4. Nothing left today: the moth rests on the last one done.

**Log**
- L1. A list's caption: "8 left, socks and t-shirts".

**All rooms**
- A1. Use the look's own tokens for ink, page and room color. The hex values here are only for things a look has no token for (grass, paper, steel, plates): the light value in light looks, the dark one in dark looks.
- A2. A row moves the piece only when the piece holds that same thing. Otherwise nothing moves.
- A3. When the piece and a line below say the same thing, the piece keeps it and the line goes or says something else.

## The rest of the app

- **Into a room.** The tapped dial word flies to become the title (560 ms), while the old piece leaves in 240 ms and the new one arrives in its own way. Going back runs it in reverse.
- **A door.** Pulling the lower half up opens it as far as he pulls (170 pt for all of it) and it settles open past 38%. The keystone stays.
- **Rows drive the keystone.** Sliding down a list swells the row under the finger (weight 600 to 860, scale 1.1) and calls `point(i)`.
- **Tess's eyes** follow the finger, on top of what she already looks at (384).

## Order

1. The shared contract, the clock and the Deck
2. Watch and Purse
3. Log, Galley and Lookout
4. Bridge, checked against every earlier mosaic feature
5. The cloth, once the Chart room itself is in a phone build
6. Room changes, doors and rows

None of this goes into the phone build now in progress.

## Not decided here

- Whether tapping "Start" grows the bar into the board, or the board drops in behind it
- Meadow art for more than five kinds of flower
