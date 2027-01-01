# Tess-built rooms: board sheets

The design and its reasons are on the Tess-built rooms page (`index.html` here; research in `research.md`). These sheets draw it in the app's real frame on the board (`docs/design/boards/r66/index.html`, map entry "Chart room (experimental)").

## Sheet 357: the Chart room, blank, built by talking

- The room opens as the bare frame. Title, Line, Keystone, Caption, Widget and Doors are each drawn at their exact shell frame as a dashed outline, inset 2 pt, with the place's name in 11 pt ink 2 at its top left. Nothing else is on the screen except the action word and Tess
- Action word bottom left: "Say", in slate. Its small line shows the next thing to say on the board; on the phone it reads "what to build"
- What he said shows in the Widget place in Newsreader italic 20 pt, ink 2, in quotes, while Tess works. It leaves when the change sets
- A change lands as a ghost: its parts at 38% ink in their own places, and that place's label hides so nothing overlaps. The 2-second drying line, 1 pt in the room color, runs along the foot of each filled place. When it reaches the end, the ghost sets to full ink, the outline lets go, and the receipt reads "Plants, set" with Undo
- Reach: a change that lets the room write his data ("Let me mark one watered") shows its own wine line, "This room can now mark plants watered", with Allow. Nothing writes until he taps it. Undo takes the permission back with the change
- After Allow, the action word becomes "Watered" with "the orchid" (the thirstiest plant). Tapping it marks the plant, the glow and the line move to the next thirstiest, and the receipt "Orchid, watered" carries Undo
- The keystone here is four Outfit numerals (days since water) over the plant names; the thirstiest one is wine and breathes slowly. It is a last-time number, not a streak
- Reduce Motion: the drying line is drawn whole and nothing breathes; the change still waits 2 s before it sets
- Probe: `docs/design/boards/r66/pch.js` (4 sentences, ghosts then set, every part inside its place, Allow, Watered, Undo)

## Sheet 358: the scaffolding comes down

- When a place sets, its dashed outline doesn't just vanish. It drops 6 pt, shrinks to 98.5% and fades out over 380 ms (cubic-bezier .4,0,.6,1), like scaffolding lowered off a finished wall
- Places that set together go top to bottom, 1 ms of delay for every 4 pt down the screen (the title first, the keystone about 36 ms later), so a two-place change reads as one motion
- Undo runs the same move in reverse: the outline rises back into place as the part leaves
- Reduce Motion: the outline only fades, 200 ms
- Builder A: the same transition on `SlotKind.parts` places, through `MotionPolicy`
- Probe: `docs/design/boards/r66/psc.js`

## Sheet 359: a built room looks like a designed one

- Board map entry "Chart room (experimental)", screen "After a dozen sentences". This is the plant room after twelve sentences, and it renders through `landingV3`, the same player every preset room uses. That is the R1 promise: a room built by talking has the same places, moves, type and rules as the Galley or the Watch, with nothing that marks it as generated
- The sentences that built it, in order:
  1. Make this my plant room
  2. Put them on the keystone by when I last watered
  3. Glow the thirstiest one
  4. Let me mark one watered (Allow)
  5. Under the title, show what's thirsty, what's due this week, and light
  6. Put the thirstiest plant in the widget with how to water it
  7. Then the monstera, then the basil, which needs repotting
  8. Use the watering can for the first two
  9. A door for each plant, with when I last watered it
  10. Say how often and where each one sits
  11. Keep a Say word to change things
  12. Make it teal
- What each part is: title (`title`), switcher with Thirsty, This week and Light (`line` with needs `lines`), keystone (`row` with `top`), caption (`line`), widget (`list` of three, glyphs from the vetted set: can, can, grove), doors (`doors`, four, each bound to a plant), action words Watered and Say (`actionWord`)
- Colors: teal for the room, wine for the thirstiest, ink, and the glyph's own green. That is four, inside the 3 to 4 rule
- Door summaries are last-time lines and steady facts ("Last watered Wednesday", "Water every 7 days"), never a run of days
- Probe: `docs/design/boards/r66/pcf.js` (no overlap between places, nothing clipped)

## Sheet 360: point, then say

- In the Chart room, a tap on a place that holds something picks it for 30 seconds. A solid 1.5 pt slate line comes up 6 pt outside the place's frame, so it never touches the words inside, with a light haptic tick
- The action word names the place: "Say" with "what to change about the keystone". Whatever he says next changes only that place. This is the "this" of the Tess frame (a touch within 30 s), made visible
- Example on the board: pick the keystone, then "Make this calmer". The keystone goes ghost with the drying line and sets with its breathing slowed from 3.6 s to 7 s (the motion trait, one step calmer). The receipt reads "Keystone, calmer" with Undo
- Tapping the same place again, or 30 s passing, lets it go. A ghost can't be picked
- Builder A: the pick is `RoomState`-level UI, not a patch (it writes nothing). Core: the job's context sends the picked place's part ids first, and the validator refuses a patch that touches other places while one is picked, with "That changes more than the keystone. Say it again without picking?"
- Reduce Motion: the line appears without the 220 ms fade
- Probe: `docs/design/boards/r66/ppt.js`

## Sheet 361: the two ways Tess says no

The board's Chart room now has six sentences. Two new ones come before "Let me mark one watered", one for each way a change can't happen as asked.

- **A rule says no.** "Put a box around each plant" breaks the house rule (no cards or boxes). Nothing changes and no ghost appears. After the heard line, Tess answers in her own voice in the widget place (Newsreader italic 20 pt, ink): "No boxes in this house. Bigger numbers instead?" The receipt reads "Boxes, not here" with the button "Bigger numbers". Tapping it runs the offer as a normal change: ghost, drying line, set ("Numbers, bigger", Undo; the keystone numerals go 64 to 80 pt)
- **The kit says not yet.** "Make the keystone a ring of pots I can spin" needs a part the kit doesn't have. Nothing changes now. Tess says "A ring that spins is a new kind of part. I'm building it on the Mac, and it comes with your next install". The receipt reads "Ring, queued for your next install" with Undo, which takes it off the queue
- Tess never says "can't" or "error". A refusal names the rule in plain words and, where one exists, offers the nearest thing the rules allow
- The action word's small line keeps his own capitals ("make the keystone a ring of pots I can spin")
- Core: a validator rejection that has a nearest allowed change returns it as `offer` (a patch) with the reason line, so the receipt's button can run it with no second model call. A kit miss returns `queue: <part name>` for R5's Mac part builder; until R5, the queue is a list in the room's settings that the install notes read
- Probe: `docs/design/boards/r66/pno.js` (no ghost on refusal, keystone unchanged, offer runs, queue set). `pch.js` now walks all six sentences

## Sheet 362: the room remembers every sentence

- Hold the room's title (450 ms, a soft double haptic) for its history. It opens in the widget place: every sentence said to this room, newest first, each with the time it was said in Outfit at the right edge. The current version is the line in ink 600; the rest are ink 2. Long sentences wrap; nothing is cut
- Tap a line to see the room as it was then. Every place shows that version as a ghost (38%), and the action word reads "Go back" with "to how it was at 1:18 pm"
- Go back sets that version. The receipt reads "Back to 1:18 pm" with Undo, which returns to now. Going back is itself a change in the history, so nothing is ever lost
- Close (the action word while the list is open) or holding the title again shuts it. Tapping the current line ends a preview
- Refusals and queued parts are in the list too, since they were said; going back past them changes nothing they didn't change
- Fix found on the way (amends 358): a ghost's dashed outline crossed the first letters of its words, because content starts at the place's left edge and the outline sat 2 pt inside it. The outline now comes down when the ghost lands, not when it sets. The drying line alone marks the place while it dries, and Undo still raises the outline back
- Core: the history is the room's op log filtered to its op groups, each with the sentence as its note. "Go back to" writes one op group that is the inverse of every group after the chosen one. Builder A: preview renders the chosen version without writing
- Probe: `docs/design/boards/r66/phi.js`

## Sheet 363: other ways

- Swipe across a set keystone to see the next way Tess would draw it. The glass lens sits under the finger for the swipe only. The keystone follows the finger held back (a third of the travel, never past 28 pt), and there is one light haptic tick at 40 pt, where letting go takes the next way
- The ways, in order: four numbers in a row (what he asked for), one big number for the thirstiest (112 pt, "days" at half size beside it, the other three listed small at the right), and a ladder (names on the left, numbers right-aligned, both stepping down in size from the thirstiest). Swiping right goes the other way round
- The way he swipes to shows as a ghost (38%) in the keystone place. Tess's line in the widget place says which one it is: "One big number, for the one that needs you" (sheet 371 took out the "2 of 3" it first opened with, a counter the house rules don't allow). The action word reads "Keep" with "one big number"
- Keep runs the 2-second drying line and sets it. The receipt reads "Keystone, one big number" with Undo. Swiping back to the way that is set drops the ghost. Nothing is written before Keep, and leaving the room drops a ghost
- The transition is the witty part: every number is the same element in every way, so it flies to its new spot and size (the orchid's 6 grows from 64 pt to 112 pt, the basil's 1 slides into the side list), while the names fade in after 200 ms. Reduce Motion: no follow, no flight; the ghost changes in place
- By voice: pick the keystone and say "Show me other ways". The same first ghost opens
- A short swipe (under 40 pt) springs back with a small overshoot and changes nothing. A swipe never picks the place, and a tap still does (sheet 360)
- Builder A: a way is a `look` trait value on the part (`way: row | one | ladder`), so each way is a renderer of the same `row` part, not a new part. Number views carry `matchedGeometryEffect` keyed by the bound object id, which gives the flight for free. Core: a "show me other ways" sentence returns up to three `look` patches as variants; the room keeps them as unwritten previews, and Keep writes the chosen one as a normal op group
- Probe: `docs/design/boards/r66/pvw.js` (three ways, nothing outside the keystone place and no overlap in any way, Keep and Undo, a short swipe changes nothing, the voice path)

## Sheet 364: the room stays live

- A room built by talking holds no copies of his data. Its parts are bound to his plants, so when one changes, the room re-ranks by itself, and that move is the proof
- Watered the orchid: its 6 rolls down to 0 (the whole roll takes about 400 ms, never faster than 40 ms a step), and it walks to the end of the row while the others close up. The wine glow hands over to the monstera only once the move has settled (the last 28% of the 520 ms), with one light haptic tick. The name in the line and in the caption ("the monstera is thirsty", "the monstera first") rises 0.4 em into place after 180 ms
- The action word moves on to "Watered the monstera". The receipt reads "Orchid, watered" with Undo, and Undo plays the same move backwards (the number rolls back up to 6 and the orchid takes the glow again)
- When all four are watered, the line reads "4 plants, all watered", the caption is just "Days since water", nothing glows, and the action word goes back to "Say anything else"
- It works the same in every way from sheet 363. In the one-number way the monstera's 4 grows out of the side list into the big spot, and the orchid's 0 shrinks into the list's end
- Reduce Motion: no roll, no walk, no rise. The room changes in place, and the haptic tick stays
- Builder A: the re-rank is `ForEach` keyed by the bound object id, inside `withTesseraAnimation`, with `contentTransition(.numericText(countsDown:))` for the roll. The glow is a separate state that follows the ranking after a short delay, so it never travels with the old leader. Core: no new work. A bind resolves at render time, which R1 already specifies
- Probe: `docs/design/boards/r66/plv.js` (order after watering, the glow and both sentences follow, Undo restores, all watered, nothing outside the keystone place)

## Sheet 365: where the room lives

- The Chart room sits in Bridge's apps dial right after Purse. Until it is named, the row reads "Chart room" in slate, and the line on the right reads "Say what it's for"
- Once he names it ("Make this my plant room"), the row carries the name he gave it and the room's color, and the line on the right is the room's own top fact, live: "Orchid, 6 days", then "Monstera, 4 days" after he waters the orchid, then "All watered". Bridge reads a room built by talking the same way it reads a preset room
- The dial keeps the old name until he turns to that row. There, once, the old name in slate lifts 0.6 em and fades (400 ms, after the dial's own 380 ms settle), and the new name rises into its place in the room's color. After that it is plain text. Reduce Motion: the new name appears, no move
- Colors, found on the way: teal, which the board gave the plant room in 357 and 359, sits ΔE76 6.8 from the Purse's 2A7878, and the two are neighbors in the dial. A room's color is how he tells rooms apart as he moves between them (the dial's focus row, the room's title, Tess's tint), so two rooms can't share one. The plant room is now olive (5E6B1F / B5BE7A), the Lists color the Log freed in sheet 280. It sits 31 or more from every room in light and 24 or more in dark. Sheet 359's twelfth sentence, "Make it teal", now gets the refusal from 361: "Teal is the Purse's. Olive, like the leaves?", and the offer runs
- New validator rule in `r1-spec.md` section 4: a room's own color sits ΔE76 20 or more from every other room's color, in both themes
- Open, for Kaushik: the same check finds the Watch (8E4A78 / D59AC4) and the Log (8A4570 / E3A3CB) only ΔE00 2.0 apart in light and 3.1 in dark, neighbors in the dial. Turning from one to the other, the color doesn't change, so they read as one plum. The design bible already lists this as open (`docs/handoff/design-bible/01-system-learnings.md`, item 3 near line 365). It needs his pick before anything changes on the phone
- Builder A: the dial reads `name`, `color` and the top fact from the Room object, so nothing about the Chart room is hard-coded in Bridge. The once-only relabel keys on the last name the dial showed, stored on the room
- Probe: `docs/design/boards/r66/prl.js` (row after Purse, slate and "Say what it's for" before naming, relabel once on focus, olive and the live fact after, opens the room)

## Sheet 366: the frame sketches itself

- A blank room doesn't appear all at once. 300 ms after it arrives (so the move in is over first), each place's dashed outline unrolls from its top left corner, where its name sits: the top edge runs right while the left edge runs down, over 440 ms, like a frame pencilled in. The places go one after the next down the screen, 70 ms apart, title first and doors last. The whole frame is drawn by about 1.1 s
- Each place's name slides in 4 pt from the left once its corner is drawn (240 ms, 140 ms after the outline starts)
- It plays only for a place that is still empty. A place that already holds something never shows its outline (sheet 358), so a half-built room sketches only what is left to fill
- It is the opposite of sheet 358, where a set place's outline drops 6 pt and lets go: the frame is drawn in when the room is new, and taken down piece by piece as it fills
- Reduce Motion: the outlines are simply there
- Builder A: a `trim(from:to:)` on each place's rounded-rectangle stroke, started from the top left corner, staggered by place order inside `withTesseraAnimation`; the name uses the same stagger plus 140 ms. No haptic
- Probe: `docs/design/boards/r66/psk.js` (staggered progress down the screen, done by 1.3 s, no animation with Reduce Motion)

## Sheet 367: a wish, and a look at tomorrow

The board's Chart room now has seven sentences. The new one comes before "Let me mark one watered".

- "Tell me when one goes a week without water" is a wish: a sentence about the future that the room keeps as a rule. It lands like any change (ghost, drying line, set) as its own line at the foot of the widget place, in ink 2: "Tess tells you when one goes a week dry". The receipt reads "Wish, set" with Undo
- Tess answers in her line: "The orchid gets there tomorrow. Tap the wish to see it"
- Tapping the wish shows tomorrow. Every number steps one day on and rises a little as it changes (320 ms, 40 ms apart). The line, keystone and caption go ghost, since none of it is true yet. The caption reads "Tomorrow, the orchid has gone a week", and Tess's line is the notice she would send: "Tomorrow morning I'd tell you: the orchid has gone a week without water". The action word reads "Back" with "to today"
- Nothing is written in the preview, and watering waits until he is back. Back, or tapping the wish again, returns to today
- History (362) goes back and the wish goes forward, and both show the room as a ghost, so the room has one way of showing a time that isn't now
- When the wish fires on the phone, it is a notice on Bridge's top lines ("Orchid, a week without water") and a notification. It never counts a run of days (the no-streaks rule): it names one plant and one fact
- Layout: in the widget place, Tess's line sits at the top, the reach line ("This room can now mark plants watered") below it, and the wish at the foot. The probe checks they never overlap
- Core (R3 preview, not in R1): a wish is a `wish` part with a condition over a bind (`daysSince(lastWatered) >= 7`), an action (`notify`, with the text built from the bound object), and a check time (morning). The validator treats `notify` as a reach widening, so it waits for Allow the first time, like a write. The tomorrow preview evaluates the condition at now + 1 day without writing. Builder A: the wish line is a `line` part in the widget place, and tapping it toggles a `RoomState.preview(.tomorrow)`
- Probe: `docs/design/boards/r66/pwi.js`. `pch.js`, `phi.js` and `plv.js` now walk seven sentences

## Sheet 368: Undo un-dries

- Undo on a change Tess made plays the change backwards. The parts go back to ghost (38%). The drying line comes back at full length along the foot of each place they filled, then runs back from right to left, faster than it came (600 ms, easing in). Then the parts let go, and the place's outline comes back up (sheet 358)
- So a change arrives and leaves the same way, and he can see exactly which places it touched as it goes
- A new sentence takes the last receipt down as it starts drying. An Undo tap can't land on the wrong change while the next one dries. The earlier change can still be taken back from the history (sheet 362)
- Undo during the tomorrow preview (367) first returns to today, then un-dries
- Reduce Motion: the change goes at once, with no line
- Builder A: the reverse drying line is the same view with its trim end animated from 1 to 0, inside `withTesseraAnimation` with an ease-in curve. The op group is marked `undone` when the line reaches 0, not when Undo is tapped, so the store and the screen agree. No haptic on the way out
- Probe: `docs/design/boards/r66/pdu.js` (ghost with the line running back, then gone and the outline back; no Undo while the next sentence dries)

## Sheet 370: Allow waits

- A change that widens what the room can do now waits for him. When "Let me mark one watered" has dried, the receipt no longer says "Watered, set". It reads "Waiting for your Allow" with "Not now", and the reach line above it, "This room can now mark plants watered" with Allow, is the only way forward
- Until he taps Allow, nothing in the room can write, and the action word stays on "Say anything else" instead of "Watered the orchid"
- Not now plays the change backwards (sheet 368) and the room is as it was before the sentence
- Allow sets it. The outline lets go, the action word turns to "Watered the orchid", and the receipt then reads "Watered, set" with Undo. Undo takes back the change and the grant together, so the room can't keep a reach he has taken back
- Before this, the receipt said "set" while the room still waited for Allow, so the screen claimed something the store hadn't done. The receipt now only ever names what is true
- Core: a patch whose validator result is `needsAllow` lands as a pending op group. It is committed (and the receipt says "set") only on Allow; Not now drops it. Undo of a committed reach patch reverts the grant in the same op group. Builder A: the receipt takes its word ("Not now" or "Undo") from that state
- Probe: `docs/design/boards/r66/pal2.js` (waiting, Not now back to six sentences, Allow then "Watered, set", Undo back with no reach)

## Ruling: the Log is violet

- Kaushik's pick, 5:39 PM PDT Oct 27, on the card from sheet 365: the Log gets its own color, deep violet 5B2277 light / BB70E1 dark. The Watch keeps its plum 8E4A78 / D59AC4, which is in the locked woodland
- Watch to Log is now ΔE00 16.5 in both themes (it was 2.0 and 3.1). Violet sits ΔE76 29 or more from every room in light and 40 or more in dark, and ΔE00 16 or more from every Ember color
- It replaces the plum 8A4570 / E3A3CB the 246 landing proposed. The Legs plum in the Deck and the word wall's twelve brick colors are kind colors, not the room's, and stay as they are
- Phone (Builder B): `Features/LayoutMode/LayoutRooms.swift` `.log` to (0x5B2277, 0xBB70E1); `Features/Notes/NotesWallLanding.swift` `plum(_:)` to violet, with its comment; `Features/Tess/SoulRoomTint.swift` `.notes, .lists` to violet. Nothing else changes
- Board: `--notes` is 5B2277 / BB70E1. Probe: `docs/design/boards/r66/plg.js` (the Log's title in violet in both looks)

## Sheet 371: taking a room down

A room Tess built is a view over his things, so taking it down is the end of the view and never of the things. The board's Chart room now ends on "Take this room down", which the action word offers once nothing waits for Allow.

- In the room: his words come up in his line as usual. Every part goes back to ghost (38%). Then each place's outline comes back up, doors first and 50 ms apart, so for a moment the room is the frame it started as. Then the outlines fold back into their top left corners, where their names sit, the same order, each 340 ms and easing in. The parts in each place fade with it. The title goes last. It is sheet 366 played backwards: the frame came in from the corners and goes out to them. Done by about 1.3 s
- The room is empty by then, so nothing slides off the screen. What is left of it dissolves (240 ms) and Bridge is under it
- On Bridge: the dial is on the room's row, which is gone. The rows from that place down close up into the gap. The one sliding into focus, the Lookout, starts as the neighbor it was (small, gray, soft) and grows into focus, and the row under it fades in from below the dial, with a small overshoot (460 ms, 40 ms apart). The summary line on the left reads the Lookout's fact
- The foot reads "Room taken down, not the plants" with Undo for 10 s. The second half is the point: his plants and their watering days are all still his, and Tess can still answer about them
- Undo opens the gap again: the row under it drops back down and the room's row comes back into focus, fading and growing in. On the board, if the room has never been seen in the dial under its new name, the relabel from sheet 365 plays then
- While a change waits for Allow (sheet 370), the action word stays on "Say anything else", so a pending grant can't be taken down with the room by accident
- Reduce Motion: Bridge simply appears with the row gone and the foot line; Undo simply puts it back
- Core: taking a room down archives the Room object and its patch history in one op group (`archivedAt`), and deletes nothing it binds to. Undo is that op group's revert. An archived room keeps its sentences, so "Bring back my plant room" later restores it exactly. Taking a room down also ends its wishes (no notices from a room he can't see) and its grants. Builder A: the dial's rows are a `ForEach` over Room objects with stable ids, so removing one moves the rows below with the dial's spring; the fold is the 366 `trim` run from 1 to 0, staggered from the last place to the first
- Probe: `docs/design/boards/r66/pdn.js` (outlines up doors first, the room gone, Bridge on the Lookout with the row closed up, the foot line and Undo, Undo puts the row back; no overlap with the foot; Reduce Motion)

## Sheet 372: a room comes back the way it was made

- A room keeps itself while he is away. Leaving and coming back shows it as he left it, with every sentence and grant in place. Before this, the board's Chart room started blank each time
- A room he took down (sheet 371) and brought back, by Undo or later by saying "Bring back my plant room", rebuilds itself the first time he opens it, the way he made it. The frame sketches in as for a new room (sheet 366). Then his own sentences go by in his line, softer (55%) and quick, and each sets its places with a short drying line (240 ms, then 80 ms to the next), in the order he said them. It is a time-lapse of his own building, about 2.2 s from the door
- Sentences that changed nothing are skipped: the box Tess refused and the ring still queued for the next install. So the replay is the room's real recipe and not a transcript
- The numbers land on today's values, not the ones from when it was built, because the plants kept going while the room was away. The grant comes back with the sentence that asked for it. If he never tapped Allow, it comes back still waiting
- Tess ends it in her line: "Back the way you made it"
- While it plays, the action word reads "Skip" with "to the room as you left it". A tap anywhere does the same: the room is there whole at once, and that tap does nothing else, so it can't water a plant by accident
- It plays once. After that the room is simply there
- Reduce Motion: the room is simply there whole
- Core: an archived room keeps its patch history in order. Restoring it replays the patches that set parts (`changed: true`), skipping refused and queued ones, against today's data. The replay is display only and writes nothing new. The room's `restoredAt` marks that the replay is owed, and the first open clears it. Builder A: the replay runs the R1 player's own patch animation at 0.12× duration, under one `withTesseraAnimation` task that a tap cancels by jumping to the final document. No haptic until the last step, then one soft one with Tess's line
- Probe: `docs/design/boards/r66/prb.js` (kept on a quick return; the replay plays, skips the refused and queued sentences and ends whole with the grant; once only; a tap finishes it and does nothing else; Reduce Motion)

## Sheet 373: touch your words to stop a change

The 2-second drying line was only a wait. Now it is the window for him to change his mind, which voice needs most, since Tess can mishear.

- While a change dries, his words in his line are a touch target (the line plus 8 pt above and below). Touching them stops it. On the phone, saying "wait" or "stop" does the same
- The drying line holds where it got to for a breath (120 ms), then runs back from there to its start, at Undo's pace (600 ms for a whole line, so less when he caught it early, never under 140 ms), easing in. Then the ghost lets go and each place's outline comes back up (sheet 358)
- Nothing was written, so there is no receipt and nothing to undo. Tess says "Stopped, nothing changed" in her line, and the action word offers the same sentence again, so trying it another way is one tap
- A refusal or a queued part (sheet 361) waits 1.2 s with his words up and no line. Touching them then stops it the same way, and the ring is not queued
- A take-down stopped half way (sheet 371) plays its fold backwards from where it got to. The outlines unfold out of their corners and the parts come back, and the room stays in the dial
- One light tick at the touch. Reduce Motion: it stops at once
- Undo (sheet 368) is for a change that has set. Stop is for one that hasn't. The two never overlap: the receipt with Undo only appears once a change has set
- Core: a patch is applied to the store only when its drying ends. Until then it is a staged op group, and stop discards it. The 2 s is the same window the validator already uses. Builder A: the drying line is the view whose trim end runs from 0 to 1. Stop pauses that animation, reads its presentation value, and animates back to 0 from there inside `withTesseraAnimation`. A tap on the heard line calls the player's `cancelPending()`
- Probe: `docs/design/boards/r66/pst.js` (stop at 1 s: the line holds, runs back, the ghost lets go, no receipt, Tess's line, same sentence offered; say it again and it sets; stop a refusal while it waits; stop a take-down half way and the room stays; Reduce Motion)

## Sheet 374: one lifecycle

- No new screen this round. Sheets 358 to 373 each added one state to how a change or a room behaves. They are now in one place, `r1-spec.md` section 9: two tables, one for a change (staged, stopped, waiting for Allow, set, un-dried, refused, queued) and one for the room (blank, live, archiving, archived, restored), each with what he sees, the way in and the ways out
- The point is that every state has exactly one look, wherever it happens. A ghost is always 38%, a line always runs left to right to set and right to left to leave, and Tess's line always says what happened in words. So the room never needs a new convention for a new sentence
- Three rules hold in every state: nothing is written before a change sets; taking a room down never deletes what it shows; every state's Reduce Motion form is its end state at once
- Core's tests get one case per arrow, and the round trips (stop, un-dry, archive then restore) must leave the store byte-identical
- Board: the Chart room's map note now lists 371 to 373

## Sheet 375: each plant gets a door

The doors place was the one place the Chart room never filled. The board's room now has eight sentences, and the new one comes before the wish: "Give each plant a door".

- It fills the doors place the way every room's doors look (sheet 283): the room's own dial on the right, under his right thumb, and the summary on the left. The rows are the plants in the keystone's order, thirstiest first, each with its days in small numbers. The focused row takes its plant's color: wine for the one that needs water, olive for the rest. The summary is where the plant lives ("By the east window")
- Taps in the dial turn it or open the focused door. They never point at the place (sheet 363), so choosing a plant and asking Tess to change the doors can't get mixed up. Pointing still works on the summary
- A door opens the plant itself. Nobody designed a page for a plant, so it gets the class's plain page, the one every object has until he says how it should look. It has a back word ("Plants"), the name in olive and one line ("Watered 6 days ago, by the east window"). The keystone slot holds its one number, with the unit at half size ("6 days", or "Today"). Below that come the caption, the care note and Tess's line: "Every plant gets this plain page until you say how it should look"
- Watering on the plant's page needs no Allow. Allow is for what a room Tess built may do. Here he is marking his own plant on its own page. The action word reads "Watered today", the number rises into "Today", and the receipt reads "Monstera, watered" with Undo. Once it is watered, the action word reads "Back to Plants"
- Back in the room, the keystone and the doors already show it ("6 2 1 0", the Monstera last). Nothing was copied, because the room only ever showed the plants. The dial stays on the plant he opened, now at its new place in the order
- Core: the doors part is a `doors` part bound to the room's list (`bind: Plant`, the list's sort), so it re-orders with the keystone. Each row's object id is the door's destination. The plain page is the class's default `ViewDef` (title, one line from the two most recent fields, the first number field in the keystone slot, notes, Tess's line), generated, not stored, until he changes it. A write from the object's own page is his own op and goes through no room grant. Builder A: the doors place uses the same door dial view as every landing. The plain page is `ObjectPage` with the generated view
- Probe: `docs/design/boards/r66/pdr.js` (doors ghost while drying, then set; keystone order, wine focus, summary; turning doesn't select the place; the plant page and its line and number; watering there with Undo; back in the room, re-ordered and still focused; no overlap with the wish, the reach line, the receipt or Tess, in paper and black). The other Chart room probes now walk eight sentences

## Sheet 376: change one plant's page, every plant gets it

A plant's plain page (sheet 375) belongs to the Plant class, not to one plant. So a change said on one plant's page reaches every plant's page, and Tess says so. This is the object model showing through in one sentence.

- Once the plant is watered, the page's action word offers "Say show when I watered it". His words come up in his line, and the new part arrives in ghost under the care note: "Last three times: Oct 25, Oct 21 and Oct 15". The 2 s drying line runs along its foot, as for any change (sheet 357)
- When it sets, Tess says what it reached: "Every plant's page has it now, not just the monstera's". The receipt reads "Every plant's page, set" with Undo. The scope is in the receipt because it is the surprising part
- Open any other plant and the part is there with that plant's dates ("Oct 23, Oct 20 and Oct 17" for the fern). Tess's line on every plant's page now reads "This page is every plant's. Say a change and they all get it"
- Undo un-dries it (sheet 368), and touching his words while it dries stops it (sheet 373), the same as in a room. One look for a change, wherever it is said
- Just one plant: "just for the orchid" makes the change on that plant alone. Sheet 378 draws it
- Reduce Motion: the line is drawn whole and the change still waits its 2 s
- Core: a patch said on an object's page targets the class's `ViewDef` (here Plant's generated page becomes a stored one at its first change). The patch result carries its scope (`class` with a count of objects, or `object` with an id), and Tess's line and the receipt are built from it. "Only for the orchid" writes an object-level `ViewDef` override that wins over the class's. Builder A: `ObjectPage` reads the override first, then the class view, then the generated default. The receipt's text comes from the patch's scope, never from a fixed string
- Probe: `docs/design/boards/r66/pcv.js` (the offer after watering, ghost and line, set with the scope in Tess's line and the receipt, Undo un-dries, a touch stops it, the fern's page has it with its own dates; no overlap or cut words in paper and black; Reduce Motion)

## Sheet 377: through a door, the name and number travel

Opening a plant's door (sheet 375) used to cut from the room to the plant's page. Now the two things he was looking at travel with him, so the page reads as the same plant seen closer, not a new screen.

- Going in: the plant's name leaves the focused dial row and grows into the page's title. Its number leaves its keystone column and grows into the page's big number. The rest of the room fades under them. Both move together over about half a second, fast at first and settling at the end, and take their new color on the way
- Coming back: the title flies back into the dial row, and the big number shrinks home into the plant's column. If he watered it, that column has moved to the end of the row (sheet 375), and the number goes there
- When the words differ, the old word never makes the trip. "Today" on the page fades where it stands in 0.1 s, and a "0" in the page's size takes its place and flies. A wide word in flight sweeps across the other columns and reads as a broken word ("Todc" at the edge), so only the word that will land is ever in motion
- The number goes first and the name a beat later (40 ms), so the name never crosses the big number. The other plants' numbers come in only after his plant's number has passed, so it travels along an empty row and nothing in flight overlaps anything at rest
- Nothing else moves. The caption, care note and Tess's line crossfade as before, and the dial keeps its place on the plant he opened
- Reduce Motion: no flight. The page and the room crossfade, and the name and number are simply there
- Core: nothing new. The flight is view-only and reads the same objects on both screens. Builder A: this is a shared-element transition keyed by the object id. The dial row's label and the page title share one `matchedGeometryEffect` id (`"\(id).name"`), and the keystone column's number and the page's number share another (`"\(id).number"`). When the two strings differ, the source fades out in place and the destination text animates from the source frame, rather than morphing the text. Neighbor columns get a delayed opacity transition on return. Run it all inside `withTesseraAnimation`, and use no flight when `MotionPolicy` reports Reduce Motion
- Probe: `docs/design/boards/r66/ptv.js` (going in: two clones in flight and the destination hidden; landed: no clones and the title and number shown; going back after watering: the name, "Today" fading in place and "0" starting at the same spot; home: the keystone reads "6 2 1 0" with the Monstera focused and nothing hidden; Reduce Motion: no clones)

## Sheet 378: one plant's own page

Sheet 376 made a change said on a plant's page reach every plant's page, because the page is the class's. Sheet 378 is the other half: "just for the orchid" puts a change on the orchid alone. The orchid gets its own layer over the class's page, and the other plants never see it.

- On the orchid's page, once every plant's page shows when it was watered, the action word offers "Say just for the orchid, show its misting". Only the orchid has a misting step, so only its page offers it
- His words come up and the part arrives in ghost under the dates: "Last misted Thursday, in Water houseplants". The 2 s drying line runs along its foot (sheet 357), and Tess's line moves down one line to make room
- When it sets, Tess says what it reached and why: "Only the orchid's page, the others don't get misted". The receipt reads "The orchid's page, set" with Undo
- "Water houseplants" is in the Watch's plum, because the misting lives in that routine (its third step, "Mist the orchid"). Tap it and the routine opens. Its back word reads "Orchid", in olive, so the way back names where he came from
- The orchid's page then says how it is built: "The misting is the orchid's own, the rest is every plant's". The fern's page is unchanged, with its dates and "This page is every plant's. Say a change and they all get it"
- The parts stack from the care note down. If the dates are ever taken off, the misting moves up into their place and leaves no gap
- Undo un-dries it (sheet 368), and touching his words while it dries stops it (sheet 373). Reduce Motion: the line is drawn whole and the change still waits its 2 s
- Core: "just for the orchid" writes an object-level `ViewDef` override on the orchid (sheet 376), holding one part. The part is bound through a link, not copied: `Plant.orchid -> Routine.plants.steps[2]`, and its line reads that step's last done date. The patch result's scope is `object` with the orchid's id, and Tess's line and the receipt come from it. Undo removes the override. When an override holds no parts, it is deleted, so the orchid falls back to the class page. Builder A: `ObjectPage` lays its parts out from the override, then the class view, then the generated default, stacked with no fixed slots. A part bound to another object renders that object's name as a link in the other room's color. Opening it pushes that object's page with `from` set, and the back word reads `from`'s name in its color
- Probe: `docs/design/boards/r66/pob.js` (the offer after the dates set, ghost and line at the part's foot, Tess and the receipt name the orchid, the link in plum in paper and black, the routine opens with "Orchid" as its back word and returns to the orchid, the fern's page has no misting, Undo un-dries, a touch stops it, no overlap or cut words; Reduce Motion)

## Sheet 379: misted in the routine, the orchid knows

Sheet 378 bound the orchid's misting line to the Water houseplants routine through a link. This sheet shows why it is a link and not a copy: check the step off in the routine, and the orchid's page already says so.

- From the orchid's page, "Water houseplants" opens the routine with "Orchid" as its back word (sheet 378). In the step list, the word "orchid" in "Mist the orchid" is in olive, the orchid's color, so he sees where he came in. The word is not a link: a tap on the row still checks the step off, as on every routine
- He checks "Mist the orchid" off (tap or swipe right). The receipt reads "Mist the orchid, done" with Undo, as for any step
- Back on the orchid's page, the line reads "Last misted today, in Water houseplants". The word "today" lifts into place once, a beat after the page arrives, and Tess says where it came from: "Misted in Water houseplants, so this page already knows". On the next visit Tess's line is back to "The misting is the orchid's own, the rest is every plant's"
- There is one value, not two. Opened again, the routine shows the step done because the orchid was misted today, whichever page did it. Unchecking it there, or Undo, puts "Thursday" back on the orchid's page
- Opened from the Watch instead, the routine is as it always was: its grove for the back word and no colored word
- Reduce Motion: the day doesn't lift. The line and Tess's words are the same
- Core: the part reads the step's last done date through the link, and the step's check op is the only write. No new op type and no sync between the two pages. Builder B: in `RoutineView`, when it is pushed with `from`, the step label that names `from` gets `from`'s color, and only that word. Builder A: `ObjectPage` compares a bound part's value with the one it last showed, and when it changed while he was away it plays the lift once inside `withTesseraAnimation`. Tess's line comes from the op's source (the routine's name)
- Probe: `docs/design/boards/r66/pmi.js` (the routine opens with "Orchid" and an olive "orchid" in paper and black; checking it off makes the page read "today", with the lift and Tess's line; the next visit has neither; the routine shows the step done when opened again; unchecking and Undo put Thursday back; opened from the Watch nothing is marked; no overlap; Reduce Motion)

## Sheet 380: the sentence catches up

When the thirstiest plant changes, the room's sentence and caption change their name ("4 plants, the orchid is thirsty" becomes "the monstera"). Until now the new name only rose into place in the room (sheet 364), and coming back from a plant's page it was simply there. Now the change happens in front of him, the same way in both places.

- The old name lifts away and fades. The gap then takes the new name's width, so the words after it slide over (or down a line, if the sentence now wraps). Then the new name rises into the gap. The old and new names are never on screen at the same time
- Coming back from a plant's page, it starts a beat after the room arrives, while his plant's number is still flying home (sheet 377). In the room, it starts as the keystone settles. One light tick, as before
- If every plant is watered, the sentence has no name ("4 plants, all watered"), so it fades in whole
- The sentence's text is right from the first frame. The leaving word is drawn on top of the room, not in the sentence, so VoiceOver and anything reading the line never see two names
- Fixed with it: the name flies back to the dial (sheet 377) only when the dial's focused row names the same plant. Otherwise the title stays where it is and fades with its page
- Reduce Motion: the names change in place
- Core: nothing new. Builder A: the sentence is a `Text` built from runs, and the name run has a stable identity per role ("thirstiest"), not per plant. When its value changes, the old run's text goes into a transient overlay with a `.move(edge: .top)` plus opacity removal. The name run's frame animates from the old width to the new, clipped at its sides only. The new text comes in with `.move(edge: .bottom)` and opacity, 170 ms after the old one starts to leave. Run it all inside `withTesseraAnimation`
- Probe: `docs/design/boards/r66/prn.js` (back from the orchid's page after watering it: the line and caption already say "monstera", the old "orchid" is on the layer for the first frames and then gone, the new names animate; again from the monstera's page to "fern"; paper, black; Reduce Motion: no overlay)

## Sheet 381: the dates turn over

Once every plant's page shows "Last three times" (sheet 376), watering a plant changes all three dates at once: the new watering comes in at the front and the oldest drops off the end. Until now the line just changed. Now it turns over like a departure board.

- Each of the three places rolls from its old date to its new one, front first, 60 ms apart. The old date lifts away and fades, then the new one rises into the same place. On the fern's page: "Oct 23, Oct 20 and Oct 17" becomes "Oct 25, Oct 23 and Oct 20", and Oct 17 is the last to go
- It happens in time with the number rising into "Today" (sheet 375), so the whole page answers the one tap
- The dates never slide past the words between them. A first try slid each date one place along, and "Oct 20" ran over "and" on its way. Rolling in place keeps every word in its own place, and it is the same look as the room's sentence (sheet 380): old lifts away, new rises
- Undo rolls them back down, the other way, so he can see that the newest date is the one that went
- The line's text is right from the first frame. The leaving dates are drawn on top of the page and hidden from VoiceOver
- Reduce Motion: the line just changes
- Core: nothing new. Builder A: the line is a `Text` built from runs, and each date run's identity is its place (0, 1, 2), not its value. So a changed value rolls in place with `.contentTransition(.numericText(countsDown:))`, staggered by place, inside `withTesseraAnimation`. Use `countsDown: true` for Undo
- Probe: `docs/design/boards/r66/psh.js` (the fern's page with the dates set: watering rolls all three places with Oct 17 leaving, and the text is right at once; Undo rolls them back; nothing cut; paper, black; Reduce Motion: no movement)

## Sheet 382: one Undo everywhere

Sheet 307 (`docs/design/delights-290.md`) gave Tess's Undo line its manners: the word Undo thins as its 10 s run down, the line fades when they run out, and tapping Undo winds the line back. Every other Undo line on the board still cut out at 10 s, and a tap on Undo cut it at once: the receipts in every room ("Basil, watered", "Every plant's page, set") and Bridge's foot line ("Room taken down, not the plants"). Now they all behave the same.

- The word Undo stays at full ink for six seconds, then thins to 45% by the tenth. That is the only sign of time running out. There is no bar, ring or number, and the word is still a full-size target until it goes
- When the 10 s run out, the line fades over a quarter second instead of vanishing
- Tapping Undo reverses the change at once (the number goes back on the plant's page in the same frame). The line winds back from its right end in 0.22 s, as if the sentence were taken back
- A new line takes over at once at full ink, with its own 10 s. A line that was fading out is caught and shown whole
- Reduce Motion: no thinning and no winding. The line goes at 10 s, or at once on Undo
- Core: nothing new. Builder A and B: this is the shared `UndoLine` view that every room already uses. Its opacity for the word is a `TimelineView`-driven value (1 until 6 s, then down to 0.45 at 10 s), its removal is `.opacity`, and its Undo removal is a leading-edge mask. Rooms never draw their own Undo line
- Probe: `docs/design/boards/r66/pun.js` (a plant page's receipt at 1, 8, 9.8 and 10.5 s: full ink, thinning, nearly 45%, gone; Undo winds the line while the change is already reversed, then it's gone; a new line comes back at full ink; Bridge's "Room taken down" line thins and fades the same way; paper, black; Reduce Motion: none of it)

## Sheet 383: Tess's line speaks

Tap Tess's face and her answer arrives word by word, at about the pace she would say it. Her lines on the pages themselves ("Every plant's page has it now, not just the monstera's", "Stopped, nothing changed") just appeared. Now a new line from her arrives the same way, so a line on the page reads as her speaking, not as a label changing.

- Each word comes in at no ink and rises 3 pt into place, about 60 ms after the one before, with a breath after a comma. A ten-word line takes about two thirds of a second. Her face blinks once as she starts
- Only a new line is spoken. The line a page opens with is already there. A line drawn again with the same words stays still
- His own words, while they dry, are never spoken back to him. They are his, so they appear whole
- The line's text is whole from the first frame: every word is in place at no ink, so VoiceOver and anything reading the line never wait for it
- Reduce Motion: the line is simply there, and her face doesn't blink
- Core: nothing new. Builder A: Tess's line is one `TessLine` view everywhere. When its text changes after it first appears, it reveals word by word with a per-word opacity and offset transition, staggered by `0.062 s` plus `0.04 s` after punctuation, inside `withTesseraAnimation`, and it asks the Tess face for one blink. VoiceOver reads the whole string at once
- Probe: `docs/design/boards/r66/pts.js` (the plant page opens with its line still; his words while drying are not spoken; Tess's line when the change sets arrives word by word with a blink and then settles; in the room, "Stopped, nothing changed" is spoken; paper, black; Reduce Motion: no words moving)

## Sheet 384: Tess looks at what she means

Tess's eyes used to drift slowly side to side whatever was happening. Now they show what she is attending to. She reads his words, watches the change she's making, and looks at each thing her line names as she says it. When her line names nothing on the page, she looks at you.

- While his words are on the page and the change dries, her eyes rest on his words for about 0.7 s, then move to the place being filled (the title, the keystone or the widget place) until it sets. When a rule says no, she stays on his words until she answers
- As she speaks, her eyes start on you and go to each thing her line names as that word arrives. In "No boxes in this house. Bigger numbers instead?" she looks at you, then down at the numbers on "numbers". In "Every plant's page has it now, not just the monstera's" she looks at the new dates line, then up at the title on "monstera's". In "Misted in Water houseplants, so this page already knows" she looks at the misted day, then at the routine's name
- What a word means: in the room, a plant's name is its number on the keystone, "thirstiest" is the top one, "ladder", "number" or "keystone" is the keystone, and "wish" is the wish line. On a plant page, the plant's name is its title, "misted" is the misted day, and "Water" is the routine. A line that names nothing ("Stopped, nothing changed", "Back the way you made it") is said to you, eyes still and centered
- Tapping her face is eye contact too: she looks at you while she answers
- A look takes about 0.15 s and coming back takes about 0.7 s. Her cloud leans a little after her eyes. If the thing she's looking at moves (a number flying to its new way), her eyes follow it. About a second after her last word, they come home to the slow drift
- The farther the thing, the farther her eyes turn, as if she sat just behind the glass. So the title, the keystone and the line just above her are three different looks, not one look up and to the left
- Reduce Motion: her eyes are placed at once with no glide, and they rest on the first thing named for the whole line, so they make one move and one move back
- Core: nothing new. Builder A: the Tess face takes a gaze target, either a view's frame in global coordinates or "you". Its eye offset springs toward that target (settling in about 0.15 s to look and 0.7 s to return), with the cloud moving at 0.45 of the eye offset. Its size is the target's distance over 0.85 of the screen height, capped at 1, so up to 3 pt sideways and 2.2 pt up or down. `TessLine` passes each word's time and an `aim(word)` lookup that the room supplies, and the drying view sets "his words, then the place" for its 2 s. Lines and text don't change, and VoiceOver hears nothing new
- Probe: `docs/design/boards/r66/pgz.js` (the room: on his words, then the title as it dries, then home; the no line looks at you, then the keystone; stopped looks at you, eyes still; a plant page: his words, the dates line, then the title on "monstera's", then home; a face tap looks at you; text unchanged; paper, black; Reduce Motion: placed at once, first thing only)

## Sheet 385: the watered plant drinks

When he marks the orchid watered in the room (sheet 364), its number rolls down to 0 and walks to the end, and its wine faded to ink all at once. Now the plant drinks: the new color climbs up through its number and its name from the bottom, the way water climbs a stem.

- The waterline is a soft edge about a quarter of the glyph's height. It rises from the foot of the number and the name to the top in about 0.75 s, while the number counts down and walks to its place. It climbs fast and slows near the top, the way water rises in a stem
- The door, if the orchid is the one in focus in the room's dial, drinks the same way, wine to olive
- Only the plant that was watered drinks. The glow handing over to the next thirstiest stays the light tick of 364, and the sentence still catches up as in 380
- Undo: the thirst sinks back in from the top down, evenly, over the same 0.75 s, as the number counts back up and walks home
- Nothing is left on the number afterwards. It is the plain number in its plain color
- Reduce Motion: the colors change in place
- Core: nothing new. Builder A: in the keystone and the dial label, a color change that belongs to the plant whose days changed is drawn as a mask instead of a color crossfade. A `LinearGradient` three times the text's height, old color above and new below with a band a quarter of the text's height between them, is masked by the text and slides up by two text heights (`.timingCurve(0.25, 0.6, 0.3, 1, duration: 0.76)` up, `(0.45, 0, 0.55, 1)` down), then swapped for the plain foreground style. Other color changes keep their crossfade
- Probe: `docs/design/boards/r66/pdi.js` with `pdi_an.py` (midway through watering, the foot of the 0 and of "Orchid" is the new color and the top is still wine; the focused door drinks; afterwards nothing is left on the number and the sentence names the monstera; midway through Undo the top of the 6 is wine and the foot is still ink, then it is the plain thirsty 6 again; paper, black; Reduce Motion: in place)

## Sheet 386: Tess watches with you

Sheet 384 gave Tess's eyes a reason to move when she listens and speaks. Now she also watches what he does with his hands, the way someone sitting beside him would.

- Turning any dial (the room's doors, Bridge's rooms), her eyes follow the word in focus as it turns. About 0.9 s after the last turn they come home
- Going all the way round, past the zero notch (sheet 306's deeper click), she blinks once. Turning back through the notch, she blinks again. A plain turn never makes her blink
- Opening a door, her eyes ride the word that flies (sheet 377: the plant's name from the dial to the page's title). They land with it on the title and stay there for 0.7 s, then come home. Coming back, they ride "Today" turning into 0 the same way
- A thing just above her, like the dial, still gets a clear look. Her eyes turn at least 45% of their full reach, so the look reads even when the thing is close. Farther things still get farther looks (384)
- Watching never speaks or changes any text. The latest thing wins: a turn while she is speaking takes her eyes to the dial, because he is what's moving
- Reduce Motion: her eyes still follow the dial, placed at once with no glide, and there is no blink at the notch. A door opens without a flight, so there is nothing to ride
- Core: nothing new. Builder A: the shared `RoomDial` sets the Tess face's gaze target to the focused label's frame on each detent (0.9 s), and asks for one blink when the detent wraps. `SharedElementFlight` hands its first flying label to the face as the target for its duration, then the destination's frame for 0.7 s. Gaze size has a floor of 0.45
- Probe: `docs/design/boards/r66/pwt.js` (turning to the monstera, she looks at it, then comes home; past the notch to the basil she blinks; to the fern she doesn't; opening the orchid's door, her eyes are on the flying name, then on the title, then home; paper, black; Reduce Motion: she follows the dial with no blink and nothing to ride)

## Sheet 387: everyone's had a drink

Watering the plants one by one in the room, each one drinks (385) and the sentence catches up (380). When the last thirsty plant drank, the sentence said "4 plants, all watered" and nothing else happened. Now Tess marks the moment, quietly.

- Only on the last one. Watering a plant while another is still thirsty says nothing, as before
- Tess says "Everyone's had a drink", word by word (383), looking at the keystone as she says "Everyone's" (384)
- Her eyes smile once: for about 1.6 s they close into two small arcs, then open again. It is the only time her eyes take that shape on this board, so it stays worth something
- It is not a count or a reward. There is no number of days, no "all four" and nothing kept for next time (no streaks). It's her noticing, then the room is just watered
- Undo, within its 10 s, takes the line back and opens her eyes, and the basil is thirsty again
- Reduce Motion: the line is simply there, and her eyes change shape at once and change back
- Core: nothing new. Builder A: the Tess face gains a `smile` expression (the eye ellipses crossfade to two arcs, 0.1 per frame toward the target, about a third of a second each way), requested for 1.6 s. The room asks for it when a write leaves no plant with days since water above 0. The line goes through `TessLine` with `aim` naming the keystone for "everyone"
- Probe: `docs/design/boards/r66/pjy.js` (three waterings say nothing; the fourth says "Everyone's had a drink" in four spoken words while her eyes smile and look at the keystone; 2.6 s later the line stays and her eyes are open; the line overlaps no other place; Undo clears it and names the basil; paper, black; Reduce Motion: there at once, no spoken words)

## Sheet 388: the ticket comes off the rail

On the Galley landing, Wash said "Dishes, done" and the Dishes ticket kept saying "7 waiting" on the rail. Now the rail does what a line cook's rail does with a finished order.

- Wash counts the dishes down on their own ticket, about one a beat (80 ms a dish), until it reads "the sink is clear" and "all put away"
- A beat later (about half a second) the ticket comes off, with one light tick. Its clip lets go with a small lift, the ticket tips from its left corner and rises away as it fades, and its words stay as they are while it goes. Then the other tickets spread along the rail to fill the gap
- The widget's "Since lunch, 7 dishes" card goes with it. If that card was the one showing, the next one comes up. The action word's object reads "the sink is clear"
- Undo, within its 10 s, hangs it back. The ticket comes down onto the rail and the clip catches it with a small dip, the count is back at 7 waiting, and the card and the object come back too
- Washing a clear sink only says "The sink is clear". Coming back to the Galley later, the rail has three tickets and the widget has no dishes card
- Reduce Motion: no count and no flight. The ticket is simply gone, and back on Undo
- Board fix found by this round's probe: under Reduce Motion, opening any room from Bridge looped forever on the board. It was board code only, and it is fixed
- Core: the Sink, below (there is no dishes model yet). Builder B: in the Galley's `TicketRail`, a ticket whose order is finished counts down with `.contentTransition(.numericText(countsDown: true))` stepping every 0.08 s, then leaves. Its content keeps a fixed width while its slot animates to zero (spring, 0.16 s after it starts to leave), and it rotates −4° around `UnitPoint(x: 0.3, y: 0)`, moves up 70 pt and fades. Its clip offsets up 3 pt over 0.16 s, with one light `.sensoryFeedback(.impact)`. On Undo the insertion runs in reverse and the clip keyframes from −3 pt, hold, then +1 pt, then 0, over 0.56 s. The landing widget drops the dishes item from its list and advances if it was the one showing
- Probe: `docs/design/boards/r66/pgw.js` (partway through, the ticket reads fewer than 7 waiting and is still on the rail; afterwards it is off, the three others are equal and wider and none overlap, its words did not reflow, the receipt is "Dishes, done" with no full stop, the widget has no dishes card and the action word says the sink is clear; Undo brings back 7 waiting, the card and the object; washing again only says the sink is clear; coming back shows three tickets; paper, black, and with the dishes card showing; Reduce Motion: in place)

### Sheet 388, for Core: what the sink knows

The board took a dish count for granted. The app has none, so here is the model behind the Dishes ticket, the widget card and Wash. "Cook Dish" already means one recipe in a cook session, so this is a new class with another name.

- **Sink Load** (new class, key `sinkLoad`, the same color role as the other kitchen classes). One batch of dirty dishes that went into the sink together. Fields: `count` (number, at least 1), `at` (date it went in), `label` (text, "Tacos" or "Lunch"), `source` (optional ref to the Cook or Cook Session that made it), `washedAt` (date, empty while it waits). A load is open while `washedAt` is empty
- **Who adds one**
  - Finishing a cook. `finishCooking` and `FinishCookSession` add one load in the same op group, labeled with the recipe's name (the first dish's name for a session). The count is plates plus pans plus a board. Plates are the largest serves among the session's dishes. Each recipe adds 1 pan, or its own number if the recipe has the new optional field `cookware` (number). The board adds 1. So tacos for 2, alone, is 2 + 1 + 1 = 4. Undoing the finish takes the load with it
  - By hand, for meals that were not cooked here (lunch out of the fridge). There is a new action `addDishes(count, label?, at?)`. Tess can call it ("I used three more plates") and so can an App Intent. Add nothing from guesses (no meal times, no plates for leftovers)
- **When the count resets:** only when he washes. Nothing clears on its own, at midnight or ever. Loads added after a wash start a new count and a new "since"
- **What Wash writes:** a new action `washDishes(at?)` sets `washedAt` on every open load, in one op group. The receipt is "Dishes, done". Undo, within 10 s, reverses the group, so the same loads are open again with the same since. Washing with no open loads writes nothing, and the receipt is "The sink is clear". Optionally, checking off a routine step whose name has "dishes" in it (the word Watch already sorts into its home grove) runs `washDishes` in that step's op group
- **The facts:** a pure read, for example `Sink.facts(store:now:)`, gives the number waiting (the total count of the open loads), the start of the oldest open load, and the minutes. The screens show:
  - Ticket, only while the number waiting is above 0: title "Dishes", then "{n} waiting", then "since {when}"
  - {when} is from the oldest open load: "breakfast" before 11 AM today, "lunch" from 11 AM to 4 PM, "dinner" after 4 PM, "yesterday", a weekday name for the past week ("since Monday"), and the month and day before that ("since October 20")
  - Widget card, only while above 0: header "Since lunch" (the same {when}, sentence case), big "{n}" with "dishes" ("dish" for 1), then "Waiting in the sink", then "About {m} minutes". {m} is 1.5 minutes a dish, rounded to the nearest 5, at least 5. So 7 dishes reads "About 10 minutes"
  - The Wash object reads "{n} dishes", "1 dish" or "the sink is clear"
- **Walls:** dishes are not private, so the count may show in widgets, backups and logs, and may go to Claude. Keep `washedAt` only for "last washed". Never count clear-sink days or washes in a row (no streaks)
- **Sample data:** one open load, count 7, labeled "Lunch", at 12:40 PM today. That is the board's "7 waiting, since lunch"

## Sheet 389: the walk goes up on the board

On the Deck landing, Log ("yesterday's walk, 32 min") only said "Walk, 32 min, logged". The blackboard above it didn't change, though the board is where the Deck keeps its record. Now the words he tapped go up on the board.

- Log lifts its own object off the action word. The words rise to the blackboard and settle into the gap between the week's ticks and the lifts, at the size the chalk will write them, turning from ink to chalk white on the way. As they rise, the first letter becomes a capital: "Yesterday's walk, 32 min"
- Where they land, the chalk takes them over, letter by letter. The type is rubbed away just behind the chalk's tip, so the line is never written twice. A little dust falls from the tip (305), and there is one light tick as the chalk touches
- The object under Log moves on to "what you did". Tapping Log again only says "Say what you did, Tess files it" and writes nothing
- The receipt is "Walk, 32 min, logged". Undo, within its 10 s, wipes the line from its right end and leaves a faint ghost that fades over about 2.6 s, as real chalk does (290). The words ease back under Log
- The line stays on the board. Coming back to the Deck later, it is there, and Log offers "what you did"
- Reduce Motion: no flight and no dust. The line is simply on the board, and on Undo it is simply gone, with no ghost
- Core: the board's Log object needs a fact the app doesn't have yet. The app writes workouts to Health but reads none, so there is no "yesterday's walk, 32 min" to offer. This needs a Health read of walking workouts that aren't in the training log yet (the newest one, its day and minutes), and an action that logs it as an activity in one op group with Undo. Until that exists, the app's Log keeps opening This week, and this transition waits for it
- Builder A: the flight is the shared foot-to-keystone move. When a foot action writes a line onto its keystone, its object label flies there (`matchedGeometryEffect`-style, 0.56 s, `.timingCurve(0.3, 0.8, 0.3, 1)`), scaled to the written line's width, with its color going from ink to the keystone's chalk. On the Deck, the chalk line then reveals left to right over 0.7 s, with the label masked away behind the same edge, and one light `.sensoryFeedback(.impact)` as it starts. Undo plays the existing wipe and ghost
- Probe: `docs/design/boards/r66/pdk.js` (before: Log offers yesterday's walk and the board has no line. Just after the tap: the words are in flight, Log reads "what you did" and the receipt has no full stop. Partway: the flying words are rubbed away as far as the chalk has written. After: the chalk line is on the board and fits between the week and the lifts. Undo: the line goes, the ghost fades to nothing and the words are back. Logging again only says how. Coming back shows the line. Paper, black; Reduce Motion: in place, no flight, no ghost)

## Sheet 391: the Lookout sets the alert, and the page notes lose their stop

While checking the Lookout's door pages against sheet 284, the board itself had two slips. Both are fixed in v114.

- **The Lookout's level 1 foot said "Add, to Hours".** Every door page's foot was "Add" and "Ask", but nothing can be added to the weather. On the Lookout's door pages it is now "Alert" with "before rain", then "Ask" with "Tess about {door}". Across on the Door title changes only Ask's object, and Alert stays. Alert's receipt is "Rain alert on, you’ll hear 30 minutes before", with Undo. The other rooms keep Add, since each has something to add to. On the board, a room's level 1 foot comes from `lvFoot` (the room's own `foot`, or Add and Ask)
- **Four page notes ended in a full stop.** Each one is the single line under an item page's body, and each is now unstopped:
  - the hour's advice, "Take the umbrella if you go out after 6:30";
  - the lift's "Last time: 180 lb, 4 sets of 5, easy";
  - the walk's "Rain from 7 tonight, go before 6:30";
  - the journal's "Thirsty, not lost, one line waters it".

  A note's own text, and Tess's words in a note she kept, keep their stops
- Checklists for the builders: `docs/design/levels/lookout-checklist.md` is new. The Log and Galley checklists now note what Builder A's `ios/deck-levels` already has
- Probe: `docs/design/boards/r66/pft.js`. It reads every door page and item page in every room: Door title, line, caption, rows, facts, body note and foot. None ends in a full stop. On the Lookout, the level 1 foot is Alert before rain, and after across to Tonight it still is, with no Add anywhere. It fails on the v113 board with the four notes and "Add"

## Sheet 392: the Watch's pages plant, and agree with themselves

- **Fifth door.** It is "Across the lake" on the landing and on its page, as in the landing contract. It was "Weekly". Its line reads "3 weekly, Badminton is next"
- **The Watch plants.** The level 1 foot is "Plant" with "a routine for today", "a routine in {door}" or "a routine across the lake", then "Ask". It was "Add"
- **The page and its line count the same things.** Today said "3 tended, 4 to go" over five rows, and Stretch was both done and due at 8. Today now has all seven rows, with what's left first and what's done last. Stretch is at 8 everywhere, and Tidy is done
- **Journal is dry since Thursday, not Saturday.** The woodland calls a tree thirsty after three days (248), so one dry day couldn't be it. Its last line was Wednesday, on the landing, in Tess's line and in the week
- **The week has a story under it.** The `week` body filled a third of its block. Under the seven days there are now three plain facts: Last time, Usually and In all. They are a last time and a running total, never a run of days
- Read's row no longer says "12 days", and is no longer green, since green means done
- Builder checklist: `docs/design/levels/watch-checklist.md`

## Sheet 393: the Purse's pages say about, and log

- **"about" is small everywhere.** It sat at full size in the rows and the ledger, so it was as loud as the amount. It is now 12 pt in ink 2 before the number, as in the facts. The door's line drops its "$", since nothing else had one
- **An index is not an amount.** "Closes at 179" is money, so it says about. Pace 74 is an index (100 is last month at the same day), so it doesn't. The landing called it "Spend a day about 74", and now says "Pace 74"
- **October adds up.** Rent was in Kinds as already spent and also still to come on Friday. It's now only still to come: Phone on Monday, about 45, then Rent on Friday, about 1,450. Home is the lamp and the power bill, about 214
- **The Purse logs.** The level 1 foot is "Log" with the door's own thing, and "Make, an index with Tess" on Mine. When the verb changes between doors, the word leaves left and the new one comes in, as it already did between items (`lvRefoot`)
- **No rules on the page.** Food's note said "Amounts are about, never exact. Nothing here is red or green." That is a note to builders. It now says "The newest 5 of 12 this month"
- **Mine** is India and Badminton, in sentence case. "DEBTS, 4 children" went, since Debts has its own door
- Builder checklist: `docs/design/levels/purse-checklist.md`
- Probe for both sheets: `docs/design/boards/r66/pwm.js`, in paper and black. `pft.js` also checks the Watch's foot

## Sheet 394: a word wall with a few notes

Amends 246 and the Oct 24 repeat rule on the Notes doors. Kaushik's own words were "too few words, repeat words in other colors and sizes", so words may repeat. A whole note may not: two copies of a title read as two notes.

- **Six notes or fewer:** every title appears once, newest first. A title may break into 1 to 3 lines at any space, each line set to its brick's full width. The 64 pt cap goes, so one note can fill most of the wall. Minimum 13 pt. Seven or more keep the 246 packing, with no repeats
- **A row solves its own height.** For a brick of k lines, width(h) = (h - (k - 1) x 3) / (cap x sum(1 / a)), where a is a line's width per point of size. The row's h makes the widths and 3 pt gaps add up to 354. Try every set of breaks and every split into rows of up to 3 bricks, and keep the one with the least height left over
- **Fillers only when more than 8 pt is left.** One or two rows at the foot, three for a lone note. Each filler is one word: area names, then words from the titles, then nouns from a note's first line (`NLTagger`, `.lexicalClass`). If those give fewer than four, a one-word title may repeat as a word
- Two words from one title never sit side by side in title order, so fillers can't spell the title again. Skip small words ("the", "about"). A filler is no bigger than the biggest title line. It takes another color and opens its own note
- VoiceOver reads each title once and skips fillers. Private notes never supply a word. The locked Private band is made from its own label
- **What's left over** is shared between the rows. In 174 walls made from the board's notes, 159 had 8 pt or less left. The worst was 29.7 pt, for one note titled "Old recipes", which spreads to about 10 pt between rows. On the phone, a lone note may take the next word from its text until it is under 8
- `WordWallLayout.swift`: this replaces `repeats = ordered.count >= 4`. Working code to port: `packFew` in the board's `index.html`. It takes 10 ms or less for six notes
- Probe: `docs/design/boards/r66/pwf.js` (each title once, nothing outside the band or overlapping, 13 pt or more)

## Sheet 395: the empty room asks

For Kaushik's real data, where the Chart room opens with nothing in it. Board map: "Make your own (Chart room)". It replaces the blank opening of 357; the dashed outlines (his pick) and the sketch-in (366) stay.

- **One question** in the line place, 26 pt light: "What do you want to keep track of?" The line place has no outline while the question is in it
- **The outlines say what goes in them, in plain words:** Its name, How it's going, The number that matters, What the number means, What you said last, Its doors. 13 pt, ink 2. "Keystone" and "Widget" were our words, not his
- **One example at a time** in the voice slot (24, 528, 354 x 84), Newsreader italic 20: "Try" then "My coffee, how many cups and what kind". While it shows, the outlines read what it would put there: Coffee, Cups, What you had last, A door for each kind. It changes every 5.2 s: coffee, books he lends, swims. They are examples and never use his data. A tap on one says it
- The widget outline is 110 pt tall here, so the voice slot is clear of it. The voice slot never moves: Tess's lines and his words both use it in all three moments
- Action word: "Say", "what to keep track of", in slate
- **Typing is the same as talking.** Tap the voice slot below the example for the keyboard; the line he types sits just above it, and the parts form as he types. Return is the pause. Not drawn on the board
- Reduce Motion: the outlines are simply there, and the first example stays
- **The Chart room is always the empty one.** What he makes gets its own row in Bridge's dial, just above the Chart room, so the next thing always has somewhere to start. This amends 365, where the Chart room row itself was renamed

## Sheet 396: it takes shape as he speaks

- **His words come up as he says them** in the voice slot, ink 2, in quotes. A word that decides something turns the room's color, lifts off the line and lands in its place: "coffee" grows into the title, "cups" becomes the unit beside the number, "kind" becomes the word under it. 480 to 580 ms, the travel from 377
- The room takes its own color the moment it has a name. Everything is a ghost at 38% until it sets, and nothing is written. If the recognizer changes its mind, the part changes in place
- **What isn't known yet is a dashed outline.** The number is a dashed 0 and the pick is a dashed "kind". An outline is not a zero: the room never claims he had none
- **The details are read back** in the widget place as three lines, 17 pt, name at 24 and value at 128: Cups, a number. Kind, in your words. When, on its own. Up to 3 show; more are behind the door "What it keeps"
- **He stops, it dries.** A 700 ms pause, or "Done", ends the sentence. Then the 2-second drying line, and it sets. While it dries the action word is "Stop", "nothing is kept yet". Stop runs the line back, and Tess says "Stopped, nothing kept"
- Tess then asks for the first entry in one line: "How many so far today, and what kind?" She never makes one up. The action word is "Say", "how many, and what kind"
- **If the sentence already has an entry** ("Track my coffee, I've had two flat whites today"), the thing, its room and the entry arrive together. One receipt, "Coffee and 2 flat whites, kept", and one Undo for all three
- Receipt: "Coffee, made" with Undo. Undo takes down the thing and its room (368, played backwards)
- Reduce Motion: no travel and no drying line; parts appear in place and still wait 2 s

Fields to places. This is all the room is drawn from:

| Kind of detail | Where it goes | Before it has a value |
| --- | --- | --- |
| Number, amount, length of time | the big number, with its unit | dashed 0 |
| Day or time | days since, as the big number, if there is no number. "When" is added to every thing | dashed 0 |
| Choice, person, short words | the word under the unit, and a door for each | its name, dashed |
| Yes or no | the word under the unit: "Back" or "Still out" | its name, dashed |
| The thing's own name (a book) | the first detail line | "its name" |
| No number and no day | the count of entries, with the thing as its unit | dashed 0 |

## Sheet 397: the finished room, with its first entry

- **The first entry pours in.** Two fills the dashed 0 as a 2, and its ink climbs from the foot over 760 ms (385). "Flat white" lands in the dashed "kind". One light haptic
- **The keystone** fills the whole 354 x 182 slot. The number is Outfit 300 with its figures 178 pt tall. The unit (Outfit 300) and the pick (Figtree 700) are each sized to the full width that is left, 96 pt at most: the unit's top meets the number's top, and the pick's lowest ink meets its foot. The number is the room's color, the unit is ink, the pick has its own color. If a number is so wide that the words fall under 20 pt, shrink the number until they are 20
- The line reads "2 cups today, both flat white". The caption is "Cups today". The detail lines now hold the entry: Cups 2, Kind Flat white, When 9:20 am. The pick keeps one color in all three places it shows
- The doors: one for each pick, newest first, then "Every cup", then "What it keeps", where a detail can be renamed, added or taken out
- Tess: "Say the next one whenever, I'll add it up". Action word "Say", "the next one, or a change"
- Receipt: "2 flat whites, kept" with Undo. This Undo takes back only the entry, and the number goes back to its outline
- Bridge's row reads "Coffee", with "2 cups today" as its fact
- **No one-tap logging yet.** An entry he says is him logging through Tess, as in any room, so it needs no Allow. A button in the room that writes would widen what the room can do, so "let me add a cup with a tap" waits for Allow (370)
- **A second shape, to prove it's general:** "Keep track of books I lend, who has them and since when" gives Lent books in indigo, 5 days, Maya, Dune. Same rules, no drawing of its own

Room colors for things he makes. Each is ΔE76 20 or more from every room, slate and olive, and from each other, and 7 to 1 or better on the page (indigo on black 6.5). Indigo, pine and magenta moved a little on December 31, to stay clear of the Lake light colors. Tess picks the nearest in meaning that is free, then the first that is free:

| Name | Light | Dark |
| --- | --- | --- |
| Brown | 61401A | D6AE94 |
| Indigo | 323A7B | 778AE3 |
| Pine | 344D2F | 74B17B |
| Brick | 7D3120 | EE8F7F |
| Magenta | 851964 | EC75B7 |
| Leaf | 204906 | 9CCD62 |

When it can't go as asked, Tess says so in the voice slot, nothing changes, and his sentence stays there to fix:

| What happened | Tess says | Action word |
| --- | --- | --- |
| Nothing to keep in the sentence | "What should I keep about it? A number, a kind, a day?" | Say, what to keep |
| He already has one | "You already have Coffee. Add this to it?" | Add, to Coffee |
| More than 6 details | "I kept the first 6. Say what to swap" | Say, what to swap |
| A key or a password | "I can't keep that here" | Say, something else |
| The microphone is off | "I can't hear you yet. Type it, or turn the microphone on" | Type, what to keep |
| Heard nothing for 5 s | the question again | Say, what to keep track of |

For the engine side:

- The parts come from the partial result, so the job should stream its fields as it finds them (name, then each detail with its kind). The room needs each detail's source word to fly it
- The thing, its fields, its room and an entry from the same sentence are one action with one Undo. An entry he says later is its own
- A thing about money or health that he makes has to stay out of backups, logs and widgets like the built-in ones. If it can't tell, treat it as private. "What it keeps" then has the line "Stays on this phone"
- `row` with one bound object needs a new way, `block`: number, unit, pick. The other ways (363) still work on it
- Probe: `docs/design/boards/r66/pmk.js` (paper, black, Reduce Motion; three sentences; Stop, Undo and one Undo; every part in its place; never a zero before an entry)

## Sheet 398: while Tess is thinking

He has finished and she hasn't answered. This is between the pause (396) and the drying line, on the way to a new thing, an entry or a change.

- **His words stay in the voice slot, and she reads them.** Each word comes up from ink 2 to ink and back, one after the next, 110 ms apart and 620 ms each, over and over with a short rest. Her eyes go along the line. There is no spinner and nothing says "thinking"
- **Nothing changes for the first 500 ms**, so a quick answer never flickers. Then the action word is "Stop", "Tess is reading it"
- Anything already found keeps its place as a ghost. If nothing is known until the whole answer comes back, the room stays blank and only his words move, then every part lands at once
- **He stops her** with Stop or a touch on his words. The ghosts go, his words stay, and Tess says "Stopped, nothing kept". The action word is "Say", "it again, or touch your words to fix them". A second touch opens them in the keyboard (399). An answer that comes in after a stop is thrown away
- **After 4 s** the small line changes to "still reading, nothing is kept yet". Nothing else moves
- **After 12 s** she gives up: "This is taking too long, try again?". **If she can't answer** (no connection, no key, the model is unavailable): "I can't work this out right now". Both keep his words, and the action word is "Again", "with the same words". His words stay until he says something else or leaves the room; leaving forgets them
- The voice slot holds three lines: his words take two at most, showing the end of a long sentence, and her line is the third
- Stop during the drying line (396) now ends the same way, with his words kept
- Reduce Motion: the words don't pulse, and the small line says it. VoiceOver reads "Tess is reading it" once, then the result

## Sheet 399: typing it

- The empty room has a third line in the voice slot, "Type it instead", Figtree 500 15 in the room's color. A touch on words she has stopped on opens them too
- The keyboard is the phone's own, with Go as its return key. His line moves to top 436, right above it, with a caret in the room's color. The detail lines give up their place while the keyboard is up, and come back when it goes
- The parts land as he types, by the same rules as talking. A pause does nothing here, because people stop to think while they type. **Go is what ends it**, then 398 and the drying line
- Swiping the keyboard down keeps his words in the voice slot, as Stop does. Tess waits behind the keyboard

## Sheet 400: finding his things again

- **One row each in Home's dial**, after Purse, in the order he made them, so a row never moves. The Chart room is always the last of them, and always opens empty
- **At most five.** With more, the five he opened last keep their rows, still in the order made. A new one takes the place of the one he opened longest ago
- **The Chart room keeps a door to all of them.** Its doors place is blank until he makes something. Then it is a dial of everything he has made, last opened first, each in its own color with its top fact on the left ("2 cups today"). So the room where he makes a thing is also where he finds one
- While he speaks or types, that dial steps aside for the new thing's own doors
- When the six colors are used up, they go round again. The two rows next to each other never share one
- "Open coffee" to Tess works from any screen. A thing he took down (371) is in neither dial, and Tess can bring it back
- Board: "Tess takes long", "Tess can't answer", "Typing it" and "Seven things made" under "Make your own (Chart room)"
- Probe for 398 to 400: `docs/design/boards/r66/pth.js`, in paper, black and Reduce Motion

## Sheets 401 to 406

The Deck's missing pages (a routine, a day, a new lift, the full list, Add, the first routine) are in `docs/design/levels/deck-checklist.md`.

## Sheet 407: a room speaks for itself

He can talk to the Deck and the Deck answers as the Deck (`docs/ai/harness/direct-talk.md`). Only the Deck for now, but every part of this works for any room: it uses the room's title word, the room's color and the masthead place, and nothing of the keystone.

**The idea: a room's voice is the weight of its own name.** Every room page already has its name in big letters. That word is who is speaking. No badge, no face and no label is added.

| What is happening | The word "Deck" | Around it |
|---|---|---|
| At rest | weight 700 | the page as usual |
| Listening to him | each letter swells and thins between 420 and 850 with his voice, D first | his words come up under it, light, in ink |
| Thinking | one slow pass of weight from D to k every 1.7 s, 430 to 850 | his words shrink into one 15 pt line in ink 2 |
| About to speak | all letters go heavy (720 or more) | nothing else yet. This is the "who" and it comes before any words |
| Speaking | a beat up to 900 on each word | its words arrive under it |
| Can't answer | thin, 300 | one line saying why |

- **Two voices, two looks.** The Deck's words are upright Figtree 500 in the room's color. Tess's stay Newsreader italic in ink. His are Figtree 400 in ink 2. So a line is known by its look even with no name beside it
- **Where the Deck speaks in its own room**: the masthead place (24,106, 354 by 78), on the landing and on every door and item page. What was there (the switcher, or the door's title) steps up and out in 180 ms and comes back when the words go. The keystone and everything under it stays live. His question is the top line, 15/20. The Deck's words are 21/26. Two lines fit under his; when a third begins, his line rolls out of the top, and after that the oldest line goes each time. Aim for answers under 100 characters. A longer one is whole in Tess's layer
- The words stay 9 seconds after the last one, or until he touches them
- **"Talk to the Deck"** alone: the Deck says one line ("I'm here. Push A tonight, or something else?") and its name goes back to listening. No screen opens. In its own room he needs no name: holding Tess makes the room's word listen instead of opening her layer. Her eyes rest on the word while it listens and speaks
- **Away from its room** the Deck speaks in Tess's layer. The word "Deck" lifts out of the Home dial, stays sharp while Home blurs, and stands at the head of its answer at 30 pt; the words are 22/29 under it. If the dial is not showing "Deck", the word rises 70 pt into place instead
- **The five minutes after**: when the layer closes, the word "Deck" goes to rest beside Tess, 17 pt, in its color. While it is there, the next thing he says goes to the Deck. After 5 minutes, or when he touches it, or says "Back to Tess", it goes home to the dial and Tess answers. Touch area 44 pt
- **It passes one to Tess, inside the same answer.** The Deck's words go to ink 2. A copy of his question leaves its line, shrinks as it flies and lands on Tess in 520 ms. Her eyes follow it, she blinks, looks at him, and her italic line starts. His own line stays where it was, so the order never changes. In the room her line is beside her as always; in the layer it is under the Deck's
- **Slow**: after 500 ms the action word is "Stop", "the Deck is reading it"; after 4 s, "still reading"; it gives up at 12 s (sheet 398's times). Stop keeps his words
- **Claude can't be reached**: "I can't reach Claude right now, so I can't answer. The board still works". Action word "Again", "with the same words". "The board" is the Deck's own; each room names what still works in it. **No key**: "I need Claude for that, and there's no key yet", with "Add the key in Settings"
- **A change the Deck makes** is the usual pending change. The changed value is in the Deck's color until it dries, and the one Undo line says "Deck", then what changed. Every place that shows the same fact changes with it (minutes, lifts, the keystone)
- **Reading it back**: in the layer, 17 pt. The name "Deck", 17/700, stands over its words each time the speaker becomes the Deck. A handed answer reads his line, the Deck's, then Tess's. Tess needs no name
- **VoiceOver** says "The Deck" once before its words, and "Tess" when it passes to her. The word beside Tess reads "The Deck is still listening. Back to Tess"
- **Large text**: the Deck's words cap at xxLarge in the masthead place, and his line goes first when there's no room

**Motion note**

- The letters: each keeps the box it has at weight 700 (width in em), so weight changes and nothing beside it moves. Weight follows its target at 0.24 a frame at 60 Hz (about 60 ms to get halfway). While listening, the target is 420 + 430 x his voice level x a wave that reaches each letter 160 ms after the one before
- Speaking starts when `TessRunEvent.speaking` arrives. The letters go heavy at once and the words don't wait for them
- Words: 240 ms each, rising 3 pt. Streamed words appear as they come, never faster than one every 62 ms
- His words into the small line: 300 ms, `cubic-bezier(.2,.8,.2,1)`. A line stepping up: 240 ms, same curve
- "Deck" out of the dial: 460 ms, `(.25,.9,.3,1)`. Down beside Tess: 520 ms, same curve. Home to the dial: 420 ms, `(.5,0,.3,1)`
- The pass: 520 ms, across on `(.6,0,.75,.6)`, down on `(.3,.1,.35,1)`, so it bends. Scale 1 to 0.6 to 0.18
- The letters stop drawing when they reach a resting weight, so a quiet room costs nothing
- **Reduce Motion**: no wave, no flight, no stepping aside. The word takes one still weight for each state (listening 800, thinking 500, speaking 800, can't answer 300), and the small line says "Listening". Words are there at once. On a pass, her eyes go to him and her line is simply there

- Core: nothing new beyond `direct-talk.md`. Ask for rooms' answers under 100 characters when he is in the room. A room supplies one short phrase for what still works without Claude
- Builder: `RoomVoice(word:state:level:)` is one view used by the room title, the layer and the word beside Tess. `MastheadWords` holds his line and the room's, in the masthead place of `ShellContract`. The layer keeps its left edge and 17/23 pt sizes as built; the Deck's lines are a second style, not a second layout
- Board: "Talking to the Deck (407)", 11 scenes. Probe: `docs/design/boards/r66/pdk.js` (who before words, letters listen and the word keeps its width, his line stays through the pass, change and Undo, Stop and still reading, thin when it can't answer and Again answers, back to Tess by touch and by voice, read-back fits; paper, black, Reduce Motion)

**What the first app version leaves out (dd688236, Dec 29), and what I decided**

- Tess's words are upright Newsreader, as `TessFont` has them everywhere. Fine for the first version: serif against Figtree still tells the two voices apart. The Oct 15 "no italics" was replaced by the Oct 25 design (`docs/handoff/TESSERA-DESIGN.md`, `landing-contract.md`), which sets Tess in Newsreader italic. That is one change in `TessFont` for the whole app, not something to do only here
- A changed value isn't in the Deck's color while it dries. Fine for now, since the Undo line says "Deck". Next build
- Tess doesn't look at the title while the Deck speaks. Fine for now. She must still look at him when a question is passed to her. Next build

## Sheet 408: a recipe's page

The full recipe page was a page of its own from before the levels: no "Galley", the way back at top left, a list on one side, a gap in the middle, and "3 steps" as a count he couldn't open. Galley's level 2 page said how it goes but not what it needs. This is one page that does both, and it replaces both.

- The frame is the level 2 frame: "Galley", "Recipes" top right, the recipe's name (30 pt) and one line, the centerpiece live in its slot, caption, facts at 412, body at 484 (354x292), foot. It opens like every other row, not as a sheet from below. Nothing here depends on which centerpiece wins
- **Facts: serves, time, steps.** The two numbers he can touch are in the room's color; time is ink. That is the only sign that they answer, with the caption saying which: "Turn the 2 to cook for more or fewer"
- **Serves turns.** Drag it up for more, down for fewer (22 pt a step, 1 to 12, a light tick each); a tap adds one. Every amount on the page follows, top to bottom, 28 ms apart, rising for more and falling for fewer. The words "cans" and "cups" follow too, and the foot says "for 4". Time does not change. It starts at what the recipe serves, and what he last cooked it for is kept
- **What it needs (first).** One row each: name left, amount right in Outfit Light, unit at half size (10 pt least). What he hasn't got comes first, larger and in the room's color, with "Not here" under it. Once it's on the list it says "On Groceries" and goes back to ink. The rows share out all 292 pt, so six are roomy and eight are tight. Over nine rows it becomes the turning list of sheet 404, with the missing ones still first
- **How it goes.** Tap the number over "steps": the names give way to the numbered steps, and **each amount flies from its row into the sentence that uses it** (0.44 s, 34 ms apart). The third number becomes "6 needs", which takes him back the same way. The amounts inside the steps are semibold and always right for the number he turned to. The step he's on is ink with its number in the room's color; tap a step to keep his place. Text is 19 pt for up to three steps, 17 for four, 15 for five or more; past what fits, the block scrolls by whole steps
- **Foot.** With something missing, "Get / avocado and lime" comes first on what it needs, and "Cook / for 2, 20 min" is one swipe away. With nothing missing, or on the steps, Cook comes first. Get puts the missing ones on Groceries in one go, with one Undo ("2 added / Undo") beside Tess, and the foot turns to Cook at once
- Kept from the page in the app: tap the recipe's line for the original text and when he cooked it; swipe a row left to put just that one on Groceries; a private recipe says "Private recipe" and nothing of itself; his own note about a cooking is the line under the name when there is one; VoiceOver reads each row as "Avocado, 1, not here", and serves is adjustable
- An amount the recipe doesn't use in any step stays off the steps. If the app can't tell which words in a step are an amount, the step is shown as written and that amount simply fades with its row. It never guesses. If a recipe has no steps, the third fact is "needs" alone and can't be touched
- Large text: at accessibility sizes the page scrolls as one, needs first, then steps, with no flight. Reduce Motion: numbers change in place and the two faces swap at once
- Recipe text keeps its full stops in the app, as documents do; the board strips them
- Core: `RecipePage` needs, per step, the ranges that are amounts and which ingredient each belongs to. If that isn't stored, find them on the phone by ingredient name plus number, and keep only exact matches. Builder B: `matchedGeometryEffect` per ingredient id for the flight, `PortionDrum`'s scaling for the numbers, one `UndoLine`
- Board: "Galley, a recipe's page (408)", five scenes. Probe: `docs/design/boards/r66/prp.js` (missing ones first, for four and for three, amounts inside the steps, Get and its Undo, six and eight ingredients, three and five steps, nothing cut or overlapping; paper, black, Reduce Motion)

### Ruling: a one-line Undo leaves the action word alone (Dec 29)

Replaces the part of sheets 307 and 382 where the action word stepped aside for an Undo line. How the line thins and goes (382) stays.

- **Where**: in the foot beside Tess, right-aligned, its right edge 96 pt from the screen's right edge. What changed is level with the action word, "Undo" under it with a 44 pt touch area. Nothing above y 780
- **What moves**: only the action word's small second line, and only if it would come within 12 pt. The word itself never moves, dims or stops working. If the line is too long, the thing's name is shortened, never "Undo"
- **When it comes back**: when the Undo line goes, at 10 s or on Undo. Tapping the action word meanwhile does its job. A new change replaces the line
- **Longer answers** (over one line) move the whole action word aside until the words go or he touches them
- Lists end on a whole row above the words. No fade

### Ruling: a second ask waits its turn (Dec 29)

He says "note the size too", then "move the gym to six" while the first is still being done. The second is done after the first. Nothing new is added to the screen: his own words are the sign that it was heard.

- **While he speaks** his words come up where they always do. When he pauses they shrink into the waiting place in 300 ms, with one light tap. That move is the "heard". Tess says nothing and doesn't stop her work
- **At the foot of a room** the waiting place is the action word's small line: "Stop / then move the gym to six". It replaces "Tess is reading it" and "still reading". Stop shows at once here, without the usual 500 ms
- **In Tess's layer on Home** it is his own line at the bottom of the conversation, 17 pt, ink 2: "Next, move the gym to six". The first answer arrives above it, so the order reads ask, answer, ask, answer
- **More than one waiting**: the foot says "then move the gym to six, and 1 more". The layer shows each line, and only the first says "Next"
- **Too long for the foot**: cut after a whole word, with nothing added. The layer has it in full. If his words already begin with "then", "next" or "and", that word goes, so it never doubles
- **When its turn comes**: at the foot, his words rise from the small line to their usual place and she starts to read them (398); after 500 ms the small line is "Tess is reading it" again. In the layer, "Next," leaves and the line stays where it is. No sound, no words from her
- **The first answer isn't rushed off.** It stays at least 2.5 s, even if the second is ready
- **Undo is per ask.** The newest change has the line. When that one goes, the earlier change's line comes back for the rest of its own 10 s, 4 s at least. So a quick second ask never costs him the first one's Undo
- **Stop** stops the one being done, takes its changes back, and starts nothing by itself. The action word becomes "Go on / move the gym to six". Not touching it for 10 s, or leaving the room, lets the waiting ask go
- **"Never mind the gym"** takes a waiting ask out; its line leaves in 180 ms and nothing else is said. A correction ("no, seven") is not a second ask: it replaces the one it corrects, as built
- **If Tess has to ask him something** about the first, the next thing he says answers her, and the second goes on waiting
- **If the first gets no answer** because Claude can't be reached, the second isn't tried: "Again / both, with the same words". If only the first can't be done, she says so and the second goes ahead
- **Closing Tessera** keeps a waiting ask but never runs it (coordinator, Dec 29). When the app opens again, the action word of the first page is "Go on / move the gym to six". It stays until he touches it, asks for something else or opens another page, and it's gone the next day, when "to six" may mean something else. In the layer his line says "Not done yet, move the gym to six", and a touch on it does the same. With more waiting: "move the gym to six, and 1 more", and one touch does them in order
- The Deck and every other room's voice work the same way. A waiting line is always ink 2, never the room's color, since nobody has answered it yet
- Reduce Motion: his words are simply in the waiting place. VoiceOver says "Heard, next: move the gym to six" once
- Not drawn on the board; the words and places above are the whole of it

## Sheet 409: everyone at work

Step 2 of the agent plan (`docs/ai/harness/control-center.md`): what Tess and her experts are doing, what they did, and Stop. Sheets 409 to 412 are one piece. Nothing is built until Kaushik has tried talking to the Deck and seen these.

**The idea: whoever is helping goes and stands with Tess.** Tess leaves her corner and stands at the left of the centerpiece slot. The experts who took part leave their place in the list below and stand beside her. When it's over they go home. That shows both who worked and that they answer to her, with no lines or labels.

- Title "Tess", "Settings" top right. It opens from Settings under Tess, by asking her ("what are you working on"), and from her "Asking Claude" line when something takes long. It is never on Home. Opening it makes no Claude call
- **One picture for now and for before**, because most of the time nothing is running. At rest it shows the last ask: "Quiet now", "Answered, 1 set logged", the people who took part with what each did, then his question and the time (384). Drag across the people to go back through earlier asks ("This afternoon", "Yesterday evening"); the action word is then "Now"
- **At work**: "2 at work", each with what it is doing in plain words and the seconds. Only the letters of a working name move, with sheet 407's thinking wave. Nobody else moves, and nothing moves at rest
- Names are in their room's color only while they stand with her, so there are never more than three. In the list they are ink 2, 17 to 28 pt, the last used first and largest, each with its last deed and when. The list always fills 428 to 758
- Tess alone: nobody stands with her, and her own answer is there in her serif. A helper of an expert is named in the small line ("The Deck has a helper on the older days"), not given a place of its own
- **First day**: "Nothing yet", and each expert says what it is for
- A private room says "Private room, did something" and stays out of the list
- An ask of hers older than 7 days shows what was done, with "words no longer kept" where the question was
- Tap a name for its page (410), the question or "Open" for that piece of work (411)

## Sheet 410: one expert

- Its name in its color, "Everyone" top right, then "31 asks this month" and "About 40 cents in all". **The month's cost is here and each ask's cost is on 411**, as the agent thread suggested. Nothing about cost is on 409
- Three words, one list at a time, by tap or swipe: **Work, Knows, May do**
- **Work**: his question, how it ended, when. The newest is largest. Tap for 411. The end words are the spec's: "Answered", "Logged 1 set", "Moved 2, but Pull B not done", "You stopped it, nothing changed", "No answer, Claude couldn't be reached", "Cut off when Tessera closed"
- **Knows**: one line per thing in its notebook, with where it came from. Swipe left to forget it, with Undo for 10 s. The last row is its past talks, kept 90 days
- **May do**: plain sentences from its real list of tools, each with when it was last used. What it has never used says "never yet" in ink, since that is what he'd want to notice. Then "Nothing else". It can't be edited here in the first version
- Foot: "Talk / to the Deck" (407), or while it works "Stop / the Deck and its helper"
- Tess has the same page. It has "Small jobs" too (Home's lines, recipe links), so no spending is missing
- A private room's page shows how many asks and what they cost, and nothing of what they were

## Sheet 411: one piece of work

- The title is who he asked, then his question in full, then the steps in order. Each step is a plain sentence with who did it, in that room's color, and how long it took. **A step that took longer stands taller**, so the slow part is seen without a chart
- A step that changed something is bold and in the room's color, with "changed something". Tap it to go to the thing
- Facts at the bottom: "9 s in all", "2 cents about", "1 change". Steps can run at the same time, so their seconds needn't add up
- Foot: "Undo / the set it logged". After it, the step goes thin and says "taken back", and the word is "Put back". With nothing to undo it is "Ask / the same again". If the thing was changed again since, there is no Undo and the step says "changed since"
- More than seven steps: the block scrolls by whole steps

## Sheet 412: Stop

- While anyone works, the action word is "Stop / everything". Swipe it for "only the Deck". **Swiping a name away from Tess stops that one**, which the small line says ("Swipe a name away to stop it")
- **One stopped**: its name goes thin, says "stopped", and goes home after a second. The masthead says "The Galley won't be in the answer", and at the end "Answered without the Galley". Its helpers stop with it
- **Everything stopped**: "Stopped, nothing changed", "It cost about 1 cent". Whatever had been changed is taken back, and the name says so ("stopped, took the bench set back"). So there is nothing left to undo, and the word is "Again / with the same words"
- Something already answered isn't touched by Stop. Its Undo is on 411
- With asks waiting behind this one, the ruling above holds: Stop starts nothing by itself

**For all four**

- Motion: names travel 520 ms, `(.25,.9,.3,1)`, and size and place move together. Tess goes 480 ms after the page opens, and back to her corner when it closes. Reduce Motion: no travel and no wave; working names are weight 500, finished ones 700, stopped ones 300
- VoiceOver: "Deck, at work, reading your last six bench days, 4 seconds", with the actions Stop and Open. The seconds aren't announced as they tick. Going back through asks is an adjustable
- Large text: at accessibility sizes each page scrolls as one, and the people with Tess become rows
- Battery: the clock and the letters run only while something works and the page is showing
- Privacy: the page is masked in the app switcher. Records are kept 90 days, on the phone only, never in backups, logs or widgets
- Core: the run record and the live list of runs in the spec; a plain sentence for every tool, in both "reading" and "read" forms; stopping one expert while the others go on
- Builder: `RoomVoice` (407) draws every name. One `matchedGeometryEffect` namespace for list and stage. `Everyone`, `OneExpert`, `OneRun`
- Board: "Tess and her experts at work (409 to 412)", 16 scenes. Probe: `docs/design/boards/r66/ptm.js`

## Sheet 413: talking in the workout

The full-screen workout had no Tess, so he had to leave it to say "80 for 8". Now he touches the number and says it. The phone may be on the floor, his hands wet, the gym loud, so nothing here needs aim or a second look.

**The idea: the board is what she hears.** There's no listening screen and no bubble. The number he says is written where the number already is, at 176 pt, and the plates on the bar follow it. If it's right on the board, it was heard right.

**The bar (goes with #1506)**
- The chalk outline of a bar becomes the Deck's barbell: same steel, same colored plates, same bend and springs, at about 0.7 size. The slate, the chalk type and everything else on sheet 327 stay
- Starting a workout keeps the bar in the air. It moves from the Deck's slot down to its place on the board while the slate opens behind it (760 ms), and the words come after. That answers the open question in #1506
- Dumbbells get one dumbbell that grows with the weight, "one in each hand". The cable stack stays as built
- Drawn here in kilograms: 25 blue, 20 gold, 15 green, the rest gray. With pounds set, the bar uses #1506's pound plates

**One easy touch**
- **Everything from the lift's name down to the plates is one touch area** (402 by 380 pt). During a rest it is everything from "Rest" to the strokes (402 by 290). A knuckle is enough. Touching Tess does the same
- Dragging the weight up or down still changes it. A finger that slides less than 14 pt counts as a touch, so a slippery one still talks. Touching the time no longer starts the next set; "Start now" and the swipe up do
- "Touch the number and say it" stands under the number until he has done it three times
- One light tap and "Listening" (blue). The number goes to a ghost, because it's about to be replaced. The action word is "Stop / listening". Tess looks at the number, and the bar bends a little with his voice
- It listens until he has been quiet for 0.7 s, 8 s at most, and closes after 4 s of nothing. Never on by itself

**What's heard**
- His words come up in one line under the number (28 pt). As soon as a weight is understood it is written in the number's place and the plates slide; then the reps
- Any part he leaves out is taken from the plan: "80 for 8", "just six", "same again", "80 for 8, that was hard"
- In a loud gym, only a set, a yes or no, or one of the asks below does anything. Anything else: "Didn't catch that, touch again", and the planned set is back. Nothing is saved from noise

**The set lands**
- "Logged", one firm tap, the tick is drawn on that set, the bar takes the weight. After 0.5 s the board turns to the rest, as built
- **The rest starts when he stopped talking**, not when the animation ends
- **Undo** beside Tess, where the Undo ruling has it: "80 × 8", then "Undo" at 32 pt, touch area 110 by 76, 10 s. Undo puts him back on that set with his numbers still there. "Undo" said aloud works too

**"80 for 8?"**
- It is asked **on the rest board**. He has finished a set either way, so the rest starts at once. The time and strokes don't move, shrink or dim. The question takes the lower part, where "Then" and "How did it feel" are
- "I heard 848, was it", then "80 for 8?" at 104 pt, then **Yes** bottom left (where Done is) and **No** beside Tess, both 66 pt, touch areas at least 130 by 112. Touching the set itself is also yes, and so is the swipe up
- Two it could be: "I heard 2412, which was it", "20 for 12" and "24 for 12", 122 pt apart, and No ("neither"). The swipe up does nothing here, so he can't save the wrong one by habit
- **No** listens again at once: "Say it again". No second touch. If he says "no, 85 for 8" that is saved
- She keeps listening for 5 s after asking, so "yes" from the floor works
- **Nothing is saved until he answers.** If he doesn't, the question stays through the rest, longer than the 60 s in the rooms. When the rest ends the board is back on that set with the heard numbers filled in and "Heard 80 for 8, not saved yet". Done saves it

**Talking in the rest**
- "Next one 85", "30 more seconds", "that was hard", "skip press", "start". His words come up under "Then", where "How did it feel" was. What changes is struck through and written beside it (345), with Undo
- "What did I do last time": the answer stands in that same place for 9 s, one line, under 40 characters. A longer answer waits in Tess's layer
- Finishing the workout by voice is always asked: "Finish now?", Yes and No

**What's calm**
- The time never moves, whatever is being said. No waveform, no pulsing, no spoken answers, no sounds. Tess only looks
- Colors: white, gray, the board's blue, and the plates

**For the rest**
- Reduce Motion: the bar doesn't bend with his voice and plates are simply there; the tick, "Logged" and the turn to the rest are plain changes
- Large text: the lines grow, the lifts list goes (as built), the numbers and answers stay as they are. The longest line still fits
- VoiceOver: the area is one button, "Bench press, 80 kilograms for 8, set 2 of 3. Say your set", adjustable for weight. The question is read once, then Yes, No
- Core: the workout screen needs the live words as they come and, as soon as each is known, the weight and the reps. `TessHeardSetAsk` as built, with its lifetime set by the screen (until the lift changes) and `focus` kept. A set said here is worked out on the phone and never waits for Claude
- **Check on his phone: music.** Today's listener uses `.playAndRecord` with `.duckOthers` and `.defaultToSpeaker` and no Bluetooth option. From reading the code only, music in his headphones could drop, change quality or jump to the phone's speaker while she listens. Wanted: his music keeps playing in his headphones, at most a little quieter, and the phone's own microphone listens
- Builder A: keep the screen awake while the workout is open and in front. I found that only in the cook page (`isIdleTimerDisabled`). `HeardSetWords` stays as it is for the rooms; here it's a second layout of the same ask. `PlateBar` becomes the #1506 drawing on the slate
- Not in this sheet: hands-free listening through the whole workout, and the watch
- Board: "Talking in the workout (413)", nine scenes. The board can't hear, so each scene plays made-up words when he touches it. Not on the board: touching Tess, a spoken yes, no or undo, "Finish now?", and the longer rest and skip asks. Probe: `docs/design/boards/r66/pwo.js` (touch listens, a drag doesn't, landing and Undo, both questions, No asks again, an unanswered one isn't lost, noise saves nothing, touch sizes, no overlaps at normal and large text; paper, black, Reduce Motion)

## Sheets 414 to 417: what every app shares (December 30)

> **Corrected December 30, 5:20 PM PT.** Kaushik looked at the first drawings and asked where the scroll wheels were. They were a simplified page that left out the door wheel, its blur and the switching word. **Those all stay**: nothing on the approved landing changes unless he says so, and none of 414 to 419 is agreed. They are now drawn on the approved landing itself, one change at a time, beside how it looks today, on the board's first page ("Your layout, and six suggestions"). Probe: `docs/design/boards/r66/prv.js`. Don't build or ship any of these before he answers.
>
> - **414 is DROPPED. Kaushik picked "Drop it" on December 30, 8:40 PM PT.** The approved widget stays: big, smaller, even smaller, and the small picture, each on one line. It breaks his own rules of October 23 and 25: text fits its place on one line, three sizes, and a small picture that changes with the widget. Cut names get a shorter true name instead
> - 414 is only the widget's look here. The door summary, the lines at the top right and the action word stay as approved
> - 416 shows in the second small line at the top right, 17 to 24 pt, 400 to 800. The switching word stays large
> - 417 uses the two small lines ("Welcome back", "One thing is enough"), the widget and the action word. The switching word, the wheel and its summary stay
> - 418 is withdrawn. He approved the switching word on October 25 and it stays
> - 419 changes only how the same rows are set. Turning the door title sideways and the full list's wheel stay
> - The Log's own proposal is there too: For today, Newest, To do, Pinned, From Tess

From the shared UI and UX track. Kaushik asked for each app to be worked on by itself, with the look and the touch worked on across all of them. The short version for app threads is `docs/design/shared/guide.md`; it also has the sources. Board: "Shared by every app (414 to 417)", eleven scenes. Probe: `docs/design/boards/r66/prv.js`. Everything on the board is sample data. He hasn't seen these yet.

### 414: each place says one thing

In the build filmed on December 29 the Galley names tonight's dinner five times on one page, the Deck names the same workout four times and the Lookout says "rain" four times. The widget cuts "Black bean tacos" to "BLACK BEAN".

| Place | Its one job | Never |
|---|---|---|
| Under the title (y 106 to 174) | what is next, and when (416) | a second thing, or a count when there is only one |
| Centerpiece | the picture of now, which he can touch | |
| Caption (y 388) | what his finger is on; at rest, the hint or a fact (415) | "Tap to open it" |
| Widget (y 434 to 612) | something he wouldn't have looked for | today's main thing again |
| Door summary | what is behind the door in front, and it changes with the dial | the same three lines for every door |
| Action word | the next step, with how, not the name of the thing again | |

- The line under the title and the centerpiece may share one name, since one says when and the other shows it. After that a fact is used up
- The widget's big line is always Figtree 700 at 36 on 40, in every room. Numbers are Outfit 300 at 58. This replaces the Deck's Barlow capitals and the Galley's Plex capitals in the widget. Those faces stay inside the centerpieces, tickets and the workout board
- **Whole names.** One line, or two balanced lines, then the size steps down to 28. A name is never cut in a way that changes it. If it still doesn't fit, the app gives a shorter true name ("Tacos", not "Black bean")
- One line under the big line, 18 pt, ink. The second gray line and the small line drawing at the right go. **Home keeps its pixel sign**: he picked it
- The small header is sentence case, 15 pt, 600, gray. No tracked capitals
- Nothing outside a centerpiece is under 14 pt

### 415: a hint leaves once he has used it

- Today every page explains its gesture under the centerpiece for good
- The hint shows until he has made that gesture **three times on three visits or in one**, counted per gesture, on the phone. Then the line holds one fact about the room
- Not used for 30 days: the hint comes back until he has used it once
- The change happens at rest, 1.4 s after the third time, never under his finger. The fact rises 8 pt into place. No "you got it"
- Every gesture keeps its spoken way (VoiceOver action, and asking Tess). A hint that has left can be found by asking her "what can I do here"
- Needs one small shared store: gesture id, times used, last used. It's about the app, not him, but it stays out of logs

### 416: time you can feel

- Far away it is a clock, close by it is how long. More than 3 hours or another day: "at 6:30 pm", "on Thursday". Up to 3 hours: "in 1 hr 20 min", to the nearest 5. The last 15 minutes: every minute. Then "now" for 10 minutes. After that "when you are ready", light again. Never "late", never "overdue"
- The words get heavier and larger as it comes closer: Figtree 300 at 24 pt far away to 800 at 36 pt at the moment. It grows slowly at first and most in the last quarter hour. No bar, no ring, no countdown in seconds, no red
- It changes when the minute does, with no motion of its own. One soft tick at "now", only if the page is open
- Reduce Motion: the same. Large text: up to 40 pt, still one line. VoiceOver says both: "in 1 hour 20 minutes, 6:30 pm"
- Home may use it for its first thing. The live modes keep their own clocks
- **Written by Home:** `HouseTime.near(date, now:)` in `TesseraCore/Format/NearTime.swift` (ac15529b on `claude/project-thread-jpv8il`, tested on Linux) gives the words, the spoken words and a closeness from 0 to 1. Beyond six days it says the date
- A forecast stays at the nearest 5 minutes to the end; minute by minute would claim more than it knows
- The app already has `HouseTime.clock`, but the chart room, Tess's words and the Lookout each format times their own way; they move to it at the same time

### 417: coming back starts with one thing

- After 3 days or more without opening the app, a room he had been using opens like this, once: "Welcome back", "one thing is enough", then one small thing in the widget and in the action word. The caption says "Nothing piled up while you were out"
- The one thing is small on purpose, 10 minutes at most: "Just the bench", "Two minutes of tidying". Each app picks it
- **Something that can't wait goes first.** A bill due within 2 days, or an event today, is the one thing, said plainly
- It never says how many days, what was missed, or what is behind. Things that went by are put away and stay findable behind their doors
- The centerpiece is live as always, and so are the doors. Doing the one thing, or opening any door, brings the whole room back
- The Lookout never does this. The weather has no catching up
- Home already says "Welcome back" once per absence (`MosaicMoodPicker`, 3 days). Rooms read the same absence, so there is one rule, not two

### 418: the line under the title turns (withdrawn December 30, the switching word stays)

- Today the strip under the title holds a large word that switches (Now, Later, Week; Newest, Due, Pinned) and two small lines beside it. He approved that layout on October 25 (sheet 283), so **nobody takes it out before he says so**. The drawings of 414 to 417 leave it out
- Drawn instead: the strip is one thing and its time, the whole width. A tap or a swipe up turns it to the one after, a swipe down goes back, three at most, one light tick per turn. The widget and the centerpiece stay as they are
- What the switcher's words did moves: Later is the next turn, Week is the door it already has, and the Log's windows (Newest, Due, Pinned) are its doors
- Until he answers, the kit keeps the switcher, and 416 and 417 use the two small lines at the top right
- Rulings on the kit (centerpieces, December 30): a hint that teaches two gestures stays until each was made three times. When a room has no fact, the line is empty once the hint is learned. Days away count from the last time he opened the app or did something in it, whichever is later

## Sheet 419: the page behind a door (December 30)

What I saw in the films of December 29: seven rows, each with a 13 pt gray second line, and the last rows' names at 17 pt. Much of it says the same thing twice: "Corn tortillas" over "6 corn tortillas", "6:25" beside "Around 6:25 pm". Board: "Behind a door (419)", eight scenes, sample data. Probe: `docs/design/boards/r66/prv.js`. He hasn't seen it.

- **A row says its name and one value.** Only one row, the open one, has a second line, and that line says something new. An amount is the value ("Tortillas", "8"), never a second line
- **The open row** is 32 pt with a 17 pt line under it, 84 pt tall, its name in the room's color. When the page opens it is the one that matters now: the next routine, tonight's first lift, the first thing still to get. Not always the first row
- **The others** step down with rank, from 28 to 20 pt for name and value alike, units at half size. This keeps his rule that no list is all one size. Rows are never under 45 pt, so seven still fit, and "4 more" stays the last row
- **Slide down the list** and the row under his finger opens, the one before closes, and the centerpiece follows (`point(id)`). One light tick per row. The spring is the house one; rows change places, nothing fades in from elsewhere. It stays open where he let go
- **A tap goes straight to that thing's page,** as today. Sliding is for reading, tapping is for going
- A sideways swipe keeps its meaning (Done, Not now, in the bag). The slide starts after 10 pt up or down
- The caption is empty here unless he touches the centerpiece itself, since the open row already says it
- Times keep their "am" and "pm". Capital "PM" on the Lookout's hours becomes "7 pm"
- State colors stay, on the value, not the name: "done" in green. A closed row he has finished is ink 2
- Reduce Motion: rows are simply in their new places. Large text: names grow 10%, the second line to 21 pt; at the largest sizes four rows and "more"
- VoiceOver: one element per row, name, value and the second line read together, whether it's open or not
- Code: `RankedLayout` (weights, sizes, `showsSub`) and `LevelRowView` in `Kit/RankedPage.swift`. `LevelRow` needs nothing new, but each room checks that `sub` never repeats `title` or `value`, and says which row starts open

## Sheet 420: Training from its own data, a draft (December 30, evening)

A draft he hasn't seen. Page: https://claude.ai/artifact/TKK9N9UBvhN1joUPGkRKBX, also number 8 on the board. Input: `/mnt/project-files/data-layers/classes/shown-training.md`, three shown things at Sunday 7 pm and Monday 5:20 pm. The approved landing is unchanged: every place, size and color. Only where the words come from is new. In the board's code it is `SHOWN`, `deal()` and `turn()`.

- **Who fills what.** Push A: the widget and the action word. Bench press: the barbell and the two lines at the top. Tonight on Sunday has no name, so the next workout takes the widget. On Monday the two share an id and it shows once
- **Each amount once.** The page picks the longest wording that doesn't repeat an amount already on it. 60 kg is on the bar, so the widget says "Bench press first" and the top line says "Still going up"
- **Motion.** Only places whose words changed move. Time passed: the words change where they stand, 650 ms out, 900 ms in. He did it: they come up from the action word, 560 ms, 35 ms apart. Reduce Motion: in place
- **Not from the three things:** the door summaries, This week, This month and the run in the widget. They are read from the same week's records and plan. Overhead press "2 sets" is last Monday's count

What drawing it showed about the fields:

1. **"Sure" and "about" do say the same thing twice.** Nothing on the page needed `sure`, because the doubt sits in the time, not in Push A. One mark on each value (its amount, its time) is enough, and none on the whole thing
2. **`because` isn't enough on its own.** Bench is "he did it", but last Monday. Opened a week later it would jump up from his thumb. Motion needs what changed since he last looked, and `because` belongs to that change
3. **A line in three lengths can't fill two places.** Sunday needs "Tomorrow" on one line and "About 6 pm" on the next. The time should come as its own words beside the line
4. **Once he starts, the workout loses its name.** The same id becomes "Bench press", so nothing says Push A. The workout should keep its name and the set should be its own thing
5. **`can` needs an order.** The first is the action word. On a resting evening "Open" comes before "Start"

## Sheet 421: one tap shows what a thing is (December 30, evening)

> **Changed by his pick at 9:34 PM PT: see sheet 423.** The first tap opens the thing's page. The workings are one more tap, on the name or a number there.

A draft for his pick of 8:40 PM PT: inner workings show only when he asks. Training: https://claude.ai/artifact/TKK9N9UBvhN1joUPGkRKBX, "Tap the 60 kg". Kitchen: sheet 422, "Tap the spinach".

- **What he touches:** the thing itself. The 60 kg, the widget's big word, or a ticket that is already in front (the first tap brings a ticket forward, as today)
- **What it shows:** the same page and places. The top half stays. The widget says what the thing is. The wheel holds Made from, Linked to and Class, and the summary at its left lists them. The class's own name is only behind Class, unless it's the plainest word
- **Down:** a line that leads somewhere opens that thing the same way. 60 kg, Monday's three sets, your taps. The bottom says "This is the base"
- **Back:** the action word becomes Back, one step at a time. Tapping the thing again or swiping from the left edge does the same
- **Motion:** the words come from what he touched. Reduce Motion: in place
- **VoiceOver, for the build:** an action on the thing, "What is this"
- **Open:** a tap on the widget opens that thing's page in the app today. Here it opens the workings. One of them needs another way in

## Sheet 422: Kitchen from its own data, a draft (December 30, evening)

Page: https://claude.ai/artifact/2Fpnfvgnb9ALU1zv74PQ8j, number 9 on the board. Input: `/mnt/project-files/data-layers/classes/shown-kitchen.md`. The approved Galley, unchanged, at 5:30, 6:35 and 7:42 pm on one Wednesday.

- **The avocado and the lime are named once**, in the line at the top right. The ticket says 2. The action word points, "Get, what's missing", and doesn't name them again
- **"Going soon"** works as the widget's small header, in wine
- **Get turns into Cook** where it stands, and the shopping ticket is gone, because both things are home by 6:35
- **What the cook changed** is the Undo line: "The lime is used up". One Undo takes everything back. A tap on the line opens the full list, on the wheel: Used up, Still here, Also
- **Keep** makes the leftover, then the action word is Wash

What drawing it showed:

1. **"Needs avocado and lime" is too long** for the line at the top right (about 150 pt). It reads "Avocado, lime to get"
2. **The change line leaves after 10 s, and then its list has no way in.** Dinner should link to the cook, and the cook to its changes. Today the Dishes ticket gets there
3. **Once both are home, dinner has nothing to say** at 6:35. I wrote "Everything is here", which isn't in the file
4. **A time and its unit:** the ticket needs 7:05 and "pm" apart, so a time is a value with a unit, like an amount
5. The approved switching words include Tomorrow. This week has nothing for it, so it is left out

## Sheet 423: the page first, then its name (December 30, 9:34 PM)

His pick: "On its page, one tap on its name". Still a draft, nothing is built. Drawn for bench press and spinach, and for every other thing in the three drafts that has a page.

- **First tap:** the thing's page opens, as in the app today. It is the approved item page (sheet 284): the title, the centerpiece staying, facts, body, action word. On the bar, a tap on the weight opens the lift's page. A ticket opens when it is already in front
- **Second tap, on the name:** the title and the centerpiece stay. The lower half says what the thing is, and the wheel holds Made from, Linked to and Class
- **A number on the page** has its own workings: the 60 kg says "Next weight" and leads to Monday's sets and the plan. The name says "A lift"
- **Back:** the name again, the action word, the word at the top right, or a swipe from the left edge. One step each time: workings, page, landing
- The caption teaches it: "Tap the name for what it's made from". If hints that leave (415) is agreed, it leaves too
- **What a cook changed isn't a thing with a page.** Its line opens the list directly

## Sheet 424: Notes from their own data, a draft (December 30, evening)

Page: https://claude.ai/artifact/Mbog3nQknEgwNCgE5GThjp, number 10 on the board. Input: `/mnt/project-files/data-layers/classes/shown-notes.md`. The approved Log at 5:20, 5:40 and 8:10 pm on one Monday.

- **The empty middle line:** the verb goes big and the rest takes the middle. "Call", "The landlord", "Tap to open it". No filler, no gap. It also solves the width: "Call the landlord" doesn't fit the big line
- **When a line is really empty,** the small line moves up under the big one. A gap is never left
- **The guess** is one quiet line on the note's own page, "About the bench? Yes No", with Undo
- **Ticked on Home:** the item leaves in place, by fading, with no message. If it wasn't the one showing, nothing is seen

What drawing it showed:

1. **His words may repeat: yes, but not three times.** The wall, the widget and the All notes summary all say "Bench felt heavy". The summary should say something else when the wall already shows every note
2. **Two notes make a very large wall.** Whole phrases have to break into rows, and both rows of one note must light up together
3. **"Leaves" with a place works.** The item leaves the Log, and the to do's page still says "Done at 5:40 pm"
4. **A private half locks the whole note:** nothing to see, so nothing failed
5. **One switching word isn't a switch.** This week only has Newest. Due, Pinned and From Tess would be empty

## Sheet 425: Home from everyone's data, a draft (December 30, night)

Number 11 on the board, page https://claude.ai/artifact/NDKCxyDFfct9pJ5Aw65m5c. Input: `/mnt/project-files/data-layers/classes/shown-home.md`. The approved Home, laid out as in the Home thread's page, on one Monday at 5:20, 5:40 and 7:45 pm, with the pixel town he picked on December 29.

- **"Get" works as the big line.** "Avocado and lime" sits under it, in the green the Kitchen's Get ticket already has. Home's own line has no room, so it borrows the color of what it is about
- **A line Home made opens the evening.** The approved item page, titled Today, with the line as its name. The next thing is large, the others smaller. Its name shows Home's reason, and each of the three facts goes one step further
- **A line of another app opens that app's page,** with that room's name, color and centerpiece. The word at the top right says Bridge and leads back
- **One thing left still looks finished.** Nothing marks the missing swipe. A drag gives a little and comes back
- **Holding Call** finishes it everywhere, with Undo. The other lines don't react to holding

Changed from the input, so no fact stands twice on what he can see at 7:45 pm:

1. Galley's line is "The rest is here". "2 to get" repeats the big line
2. The Deck's line is "Done at 6:32 pm". "Push A, done at 6:32 pm" repeats the line at the top

What drawing it showed:

1. **Three things to get don't fit.** The middle line holds about 25 letters. From three on it says the count and the reason, "4 things for the tacos"
2. **"Push A and the call, done" is two things in one line,** so a tap can't open either. It opens the evening
3. **Home has no action word,** so "Tomorrow instead" is two taps away at 7:45 pm, when it matters most. Not solved here
4. **Push A takes about 30 minutes,** from its logged start and finish. The input's 55 was added later and is dropped, so Push A ends at 6:32 pm. That leaves a second free stretch of about 35 minutes before the tacos. Home's reason is therefore "The longest free time is before Push A" at 5:20 pm. At 5:40 pm only 20 minutes are left, so Push A leads, and "Get" is one swipe away with "The longest free time is after Push A". With Push A in the middle, the top lines say "Tacos from 7:05 pm" and "Groceries after Push A", and the Deck's line says "Then overhead press, 35 kg", so nothing stands twice

## His yes to 415, 416, 417, 419 and the Log's words (December 30, 11:04 PM)

"Go ahead with the suggestions but think of more and improve more things", then "Should be innovative elegant and fun and useful". Read as the five suggestions still open on the board (numbers 3 to 7). 414 stays dropped, 418 withdrawn. An install still needs his own "install" message.

- 419, shown text: one line for a long name, the shorter true name, never a second line. Only the largest text sizes may wrap
- 417: the widget's third line is filled in every room, about the small thing itself

## Sheets 426 to 431: six new ideas, AGREED December 30, 11:32 PM

Numbers 12 to 17 on the board. Each is one change on the approved landing, beside how it looks without it. Each plays once by itself with real touches, then it is his to try. "They're all good": they go into the build after the one being tested then. Build notes: `docs/design/shared/six-ideas-build.md`.

- **426, swipe a unit to turn it.** His rule of October 20. Swipe the kg: every weight on the page turns, the digits roll, the plates and the plan stay the same. Swipe the pm: the clock turns into how long until then. It is a way of looking, and saves nothing except which unit he prefers. Other way: a tap on the unit, or saying it
- **427, every line leads somewhere.** His rule of October 23. A tap on a small line sends its own words up to become the page's name, and Back sends them home. Needs what each line came from (`from` and `opens` on a shown thing), so it depends on the data layers
- **428, hand it to Tess.** Hold a word 0.26 s, carry it to her. She watches it, takes it, and the wheel holds what can be asked about that one thing. Her words are in Newsreader. The first answers come from what the app already knows, so the wheel fills at once and nothing is sent. Asking further is the paid part. Other way: "Ask Tess about this" in the accessibility actions
- **429, how long do you have?** Slide up or down on Home's big word, 5 minutes to an hour. Home shows one thing that fits. Only things whose length he has shown us, never a guess. Sideways goes back to what comes first
- **430, done things become stars.** The window goes dark, its light rises into the sky in the room's color. A tap names it. Never counted, never compared, gone the next morning. Money and health things make no star. Undo brings the light back to its window
- **431, join two notes by hand.** Hold a note, put it on another. The wall leans under the finger to show where it would land. They share a color, and each opens the other. Undo takes it apart. A word has to stand still 0.42 s first, so sliding to read stays as it is

What drawing them showed:

1. **426 and the bar's own drag meet at the unit.** Only a touch that starts on the unit turns it
2. **429 takes up and down on Home's box,** which today does the same as sideways. Holding to finish still works
3. **430 needs an end.** Stars leave at 4 am with the day

## Sheets 432 to 437 and 442: the next round, not agreed (December 30, midnight)

From his 11:32 PM message: keep inventing, Tess and the icon may be redesigned, and layout, type, sizes and colors are open. Numbers 18 to 24 on the board, and alone on https://claude.ai/artifact/AsWW1CKFjy2TMC8gyX9Xzg. Everything stands beside today's. Nothing is built before his yes.

- **432, Tess as a tile.** First try, three ways: a loose tile, only her eyes, a living drop. His answer, 11:44 PM: "I like the concept of using a tile ... I don't like the shape ... for the animations ... I think it's pretty fine", and "something between". The thick, glossy square is out. Second try: six shapes that are real tiles (halfway between cloud and tile, petal, star, clover, fan, pebble), with today's soft edge and moving colors and no thick side. Seven moods, each with its own movement. Our pick is the petal: she opens as a flower to listen, her petals turn while she thinks and close to a circle when done. At her real size she stays in the room's color
- **433, the town as the icon.** His pick, 11:45 PM: "I like the over the town, the tile pattern", and he'd like control over what it shows, "like this video". What iOS allows: no moving icon for other people's apps; light and dark change by themselves; an app can switch between icons it ships with, and iOS shows an alert each time (`setAlternateIconName`). A widget can follow the hour: entries at least about 5 minutes apart, about 40 to 70 reloads a day. So: one icon (sun half in the lake, moon at night), extra pictures for day, snow and New Year, and a wide widget with Home's own town. **The widget never gets health, calendar, body, calories, location or money.** Its next thing comes from plans, meals and routines, and the weather carries no place name
- **434, a better layout.** Three parts he can switch off one by one. *Places:* the switching word stands beside the room's name, its two lines become one row, the picture moves up 54. *Words:* 17, 24 and 88 (name 32, action 30, summary 19), no capitals. *Color:* the room's color falls in from the top like light and is gone by y 470; stronger in black; the Lookout keeps its sky. The wheel, the summary, the action word and Tess stay where they are. Home isn't changed
- **435, one line through every room.** Every picture stands on a line: horizon, bar, ticket rail, money line, night's temperatures, ground. The picture folds down into its line in 0.34 s, the line bends into the next room's line, and the next picture stands up out of it. 1.15 s in all. A swipe on the room's name goes to the next room. Reduce Motion swaps at once
- **436, put Tess anywhere.** Pick her up. She tips the bar, sits on the rail, hides behind the words, floats on the lake, and in the night sky she makes it day. She walks home after about 7 s. Never in the Purse: no play on money. It saves nothing
- **437, things that hardly ever happen.** Fireworks at midnight on New Year's Eve, a fish when he taps the lake, now and then something larger, snow on the roofs when it really snows. Nothing announces them, and nothing counts them
- 438 to 441 are Notes' four ideas for a bigger Log, agreed December 31, 12:03 AM (board 27 to 30 when joined). 444 is their title for opened pages (board 26), see the guide
- **442, more to read, just as calm** (board 24). His words, 11:57 PM: calm, but use "various elements, dimensions ... like color, font, and so on" for different kinds of information. Deck: the number's boldness is how close the weight is to his best (Outfit 200 to 630), it turns the room's color at a new best, and last time's digits stand faint behind it. Lookout: the number leans with the wind and pales with the hours, yesterday is a faint second line. Log: a word fades with the days since he opened it, and gets its ink back under the finger. Galley: a ticket yellows and its corner lifts as the food gets old. Purse: last month is a faint second line. The meanings are one table for the whole app: `docs/design/shared/dimensions.md`
- **443, better colors for the whole app** (board 25). His words, December 31, 12:03 AM: "we could probably use better color schemes. I think that's true in general for the whole app too". Three schemes on the approved landings, all six rooms at once or one by one, light and black, beside today's. Only colors change. The table is `SCH` in the board: for each room a page (three stops), words (`i`, `i2`), two colors for words (`a`, `b`) and four stronger ones for the picture (`f`). In all three the room's name and door take the first color, the big word and the action take the second, so two big things never share one, and amounts in the Purse stay in the page's ink
  - *Lake light* (our pick): each room is one hour over Home's lake. Watch is dawn, Deck morning, Lookout the real sky, Purse after rain, Galley late sun, Log dusk. The color comes from the top and fades into the page, with the next hour's color rising slowly at one side
  - *Painted rooms*: the whole page is one color with two inks, as in the workout he picked. Black is the same color, very dark
  - *Two glazes*: white or black, and two strong tile colors that contrast. The room's name is lighter at the top and pools at the bottom, as a glaze does
  - Suggested to him: Lake light for the rooms, and the room fills up with its color when a live mode starts
- **445, small lines he can play with** (board 26). His words, December 31, 12:11 AM: "we can improve the subtext ... everything we look at on the screen can be something to play with. So, yeah, let's use every opportunity". Slide along any small line and it turns to the next true thing. One rule in every room: right is later or more, left is earlier or less, 44 pt a step, one light tick, a little give at either end
  - The letters under the finger lift 4 and get bolder, the rest stand still. A turned line takes the room's color (white and bold in the Lookout)
  - A line that only told him something goes back after 3.4 s. A line that changed something (a time, a length) stays, with Undo. The action word's line stays until he acts, because it says what the action will do
  - Everything that shows the same fact follows: a workout moved to 7 moves the big number; a shorter one pales the lifts it leaves out; an hour in the Lookout turns the glass and its rain
  - A tap still opens its page (427), and a swipe on a unit still converts it (426)
  - VoiceOver: each line is adjustable, up is right. Reduce Motion: the words just change
  - Money only reads, it has no play. Its words are the page's own, never a guess about what he should do
  - Where the lines come from: past ones from the room's own history, coming ones from its plan. A room with nothing more to say leaves a line still

- **446, three whole new layouts, in layers** (board 27). After his answers below. Six layers on one skeleton: light, line, thing, words, hand, Tess. Walk, Wheel and Page differ only in what the line does. On the Deck and the Log, front page and opened page, in Lake light, with "Pull the layers apart". The rules are in `docs/design/shared/layers.md`

- **447, Tess, three new directions** (board 28), after "I liked none of them, none at all". Three ideas that share nothing but her warmth and her eyes, all standing on the line from 446, each with seven moods and her real size beside her
  - *Many tiles* (our pick): she is a small mosaic of about 90 tiles, amber at the top and deep red below. The tiles turn into what she means (umbrella, sun, tacos, the bar), trade places while she thinks, run along the line one after the other when she goes, and fall into a heap when she sleeps. On black her eyes are light. Keeps what he liked, the tile and the name Tessera, and goes with the town in tiles on the icon
  - *One sheet*: one square of paper with a corner folded over. Every shape is folded from the same nine points: a cup to listen, half and quarter to think, a gem, a bird, a boat, a house
  - *No body*: she moves into letters and numbers. They get her color and look at him. Real size means she can sit in any line of the app
  - Whatever he picks, she keeps her weight and what she can do on the skeleton (`layers.md`, part 6)

- **448, every room its own way to play** (board 29). His words, December 31, 1:18 AM: "we are overusing the font ... we should do that better", and sliding to show things is fine "for one app ... but for everything, maybe it's a little too much". So the base stays shared (the line, the places, Figtree to read, Outfit for numbers, Lake light), and three things differ in each room: what it is made of, what the hand does with it, how loud its letters are
  - *Log*: letters. Sliding over big heavy words stays here, and only here
  - *Deck*: stone. Tonight's lifts are a pile, the first one at the bottom, each as large as it is heavy. Lift one and put it somewhere else: a heavy one follows slowly and lands hard, and the order of the evening changes. One number, bolder the closer it is to his best, and no big words. It uses the Stones piece he was shown at 12:22 AM; if he picks the lifter or the flock it stays a thing he lifts. The first drawing had a barbell and plates, taken out the same hour, because he asked on December 30, 11:58 PM for something calmer than the barbell
  - *Galley*: a heavy knob, one click for each person who eats. Tacos line up on the line, the amounts follow, and it says what's at home and what to get. The dish's name is quiet
  - An idea from Kitchen: the knob is one object in both places. When he starts cooking it moves down to the front of the stove and becomes the timer knob, right for more minutes
  - *Purse*: paper. The page itself opens in folds, each fold is one payment, and the number above follows. It rests open at rent. Pulled open: what's left when October ends. Pushed shut: what's in it now. Thin numbers in one even column. Nothing hangs (his no, 1:14 AM)
  - *Bridge*: tiles. Move the sun and the evening passes: the tile clock, the windows of each room, the line under it and where the action word goes. The only place with tile letters
  - *Lookout*: frosted glass he wipes, drawn by the Weather thread. *Watch*: open, its new picture is being drawn by the Routines thread (no garden, his word 1:21 AM)
  - Each hand movement also needs a spoken way: the knob, the paper and the sun are adjustable with VoiceOver, a stone has "earlier" and "later"
  - The Deck in 446 now has light words too, so the two drawings agree

**His answer on the layouts (446), December 31, 1:33 AM: none of the three.** Walk, Wheel and Page kept the same frame: the room's name at the top left, Bridge at the top right, a hint, one big thing, two lines, the action at the bottom left and Tess at the bottom right. 434 had it too. The next round drops that frame.

**His pick for Tess, December 31, 1:29 AM:** one sheet (447). "The direction of a sheet ... is something I'm liking ... more animations ... more directions, more type of expressions ... not just facial expressions, but also ways we can express through a sheet ... fold it in various ways. 3-dimensional, we can fly it around, we can make an aeroplane, we can wrap around things ... that's the direction we should go with."

**His answers, December 31, 12:23 AM** (numbers on the board): 18, Tess's six shapes (432): "I liked none of them, none at all". 19, the icon (433): yes, changed once in a while, for important occasions and depending on the day. 20, the layout (434): no, "nothing much changed for me", change all of it. 21, one line (435): yes. 22, Tess anywhere (436): yes, but deeper, in layers with a skeleton. 23, rare things (437): yes, lots of them. 24, more to read (442): no, the faint background numbers "look bad". 25, colors (443): liked almost all of them, "we can start with these now". We start with Lake light.

- **449, Tess, one sheet of paper** (board 30), after his pick above. One square of real paper in 3D, lit from the upper left, orange outside and pale inside. She always opens before she folds into the next thing, her creases stay for about three seconds, and she stands on the line by her own lowest point
  - *How she feels*, made by the paper: rests with one corner folded over, bends toward what he touches, a cone to listen (his voice runs through it), folds in half and again to think, her lower edge moves when she talks, a spring of eight pleats when happy, folds her top down and peeks when shy, crumples and smooths out when she got something wrong, hangs over when it can't be done, rolled up to sleep
  - *What she folds into*: airplane (takes a thing where it belongs), boat, letter, house (her eyes are the windows), fan, umbrella, kite on his finger, butterfly
  - *At work*: wraps a new best like a ribbon, behind the number and round the front (Deck). Covers the amount, lift her corner to peek, lift her off to see it, tap her to cover it again (Purse). Takes a line, folds, flies it to tonight and opens there, with Undo (Log). Is the timer: what still lies out is the time left, pull her out for more, and she rolls it up (Galley). Keeps the rain off what he reads (Lookout)
  - Touch: pull her by any corner. Outward she comes along, inward she curls over, she never stretches. A tap makes her hop with a ripple. A sleeping one wakes
  - In a room she wears the room's first color, on Home she is Ember
  - Covering an amount needs a spoken way too: "cover" and "show"
  - For the phone: 2,401 points, 4,608 triangles, one drawing with one light, about 0.3 ms a step on a computer. The folds are worked out once. When nothing moves she only breathes; with Reduce Motion she stands still and changes at once. Everything is in the board, search for `const POSE=`

- **450, three layouts without a frame** (board 31). After "None of these" on 446. Nothing has a fixed place any more: no room name at the top left, no way back at the top right, no action at the bottom left, no corner for Tess. The three share nothing with each other either. Each goes from the front page into a thing and down to one lift, and starts the workout
  - *Everything shares* (our pick): the evening is one screen of color, and every thing is a stretch of it that melts into the next. What matters more now gets more height, and with height come larger letters, its time, a line, a picture. Tap one or pull it open and it takes the space; the others make room as one line each and never leave, so any of them is one tap away and there is no back button. Inside, the same rule again: Push A's lifts share its space, and Bench opens to 85 kg. Slide sideways and the evening passes: rain and tacos grow as their time comes, the clock on top goes along. Hold and the color fills the screen, the tide he picked
  - Home wears its hour from top to bottom, amber to night. An open thing floods with its own room's Lake light color
  - One line only, at the foot of what is open, and Tess stands on it. The pictures (stones, tacos, rain) come only where there is room
  - Values: a closed line is 46 points, a second line of words from 128, letters 22 to 76, every change one spring (120, 17). Words come and go in time, never half there because of a height
  - *Into the evening*: near is soon and big, far is late, small and out of focus. The one line is the road, it winds around the words to the sun. Pull the screen closer to walk, the sun goes down and it rains at 7. Tap the near thing and he walks through its name into it, where its parts stand along the next road. Tess walks ahead and flies when he hurries
  - *One sheet*: a thing is a whole sheet of paper and it is Tess, with her eyes on it. Its corners lead on: the top right is what comes later, the bottom right what's inside, the top left is back, the bottom left folds over to start. The back of each corner says where it goes
  - VoiceOver: first, a list of buttons with "open" and "start"; second, a list in time order; third, four named actions. Reduce Motion: everything changes at once, no rain falls
  - The six layers stay. A pick here only says what the skeleton does

**His answer on the layouts without a frame (450), December 31, 12:15 PM: none of the three.** Seven finished layouts are out now (434, 446, 450). So we stop drawing finished ones for him to judge.

- **451, he puts the layout together himself** (own page: https://claude.ai/artifact/V7HGKgpgS1xtpB4BDxCPAC, source `docs/design/boards/mix/`). One phone screen with five loose pieces: the picture, what's first, what's next, the rooms, Tess. He drags a piece and the rest make room, on one skeleton of rows with one or two pieces each, so nothing can overlap or leave the screen. A tap changes a piece: its look, its size, or out. "Mix" gives a new arrangement every time, twelve kinds with changing looks. The same arrangement shows in Home, Deck, Galley and Lookout
  - Every look in it is something he has liked: the town in tiles, stones, the wheel with depth blur, one line, the hour's colors, Lake light, Tess as a sheet
  - What he keeps is stored with the page (`kept/<id>`, and `now/last` for where he left off), so we read his layout as data: rows, sizes, looks, background, Tess's place
  - What he keeps becomes the skeleton in `docs/design/shared/layers.md`. Until then no landing changes

- **452, six sizes that fit themselves** (same page as 451, source `docs/design/boards/mix/` = index.html, grid.js, tess.js; copy `/mnt/project-files/shared-ui/sizes/`). His words, Dec 31, 1:24 PM: the layout "seems better", now better content, more things put together, widget-like pieces he can move, "a predefined set of various element sizes", and elements that "transform automatically to fit". Shown 1:45 PM. His answer, Jan 1, 3:37 PM: "the idea is there", a layout "like this, reworkable, adjustable", with a mode for changing it. From here on the layout has its own thread, see `docs/design/shared/layout/handoff.md`. Its sheets are 460 to 499
  - **The grid** (402 x 874): 24 at the sides, 4 columns of 72 with 22 between, 8 rows of 86 with 14 between, first row at y 62
  - **The sizes**, columns by rows: Short 2x1 (166 x 86), Line 4x1 (354 x 86), Square 2x2 (166 x 186), Wide 4x2 (354 x 186), Tall 2x4 (166 x 386), Large 4x4 (354 x 386). Its own opened page is 4x8, so opening is only the biggest size. Boxes are never drawn
  - **Fitting**: a layout is bands from top to bottom, each one piece across or two columns. Every piece has the size he asked for; the one touched last keeps it, the others change as little as they can until all fit in 8 rows. When that isn't enough, two neighbors share a row. A free row is shared out between the bands
  - **Changing form**: a piece hands back named parts for a size. A word two sizes share glides, the rest fades. It also glides from room to room (Push A on Home and in the Deck is one piece)
  - **No fact twice**: a piece leaves out what another one on the screen says. The evening from Wide up owns every time, and the pieces beside it begin with their next fact. Proposed by data layers: an id on each fact instead of names, `/mnt/project-files/data-layers/sizes/README.md`
  - **Each its color**: every piece has its room's color behind it, and the colors run into each other without an edge
  - What he keeps: `kept2/<id>`, where he left off: `now/grid`

What the first round of modes taught us (his words, 11:47 and 11:53 PM): he turned down how the workout mode looks (text, colors, format, layout), and in cooking he likes what is on the page but not the font, the sizes, the placement and the timers. See `docs/design/shared/modes.md`.
