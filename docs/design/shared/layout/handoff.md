# The movable layout: what the UI and UX thread hands over

January 1, 2027, 3:45 PM Pacific. From "Improve UI and UX across apps" to "Design the movable layout system", which now owns the grid, the sizes, the edit mode and how pieces change form. UI and UX keeps the look, type, colors, motion, Tess and each room's own way to play.

## What he said

- Dec 31, 1:24 PM, after seven refused layouts: "the layout now seems better", wants more content, better put together, widget-like, "a predefined set of various element sizes", and elements that "transform automatically to fit"
- Jan 1, 3:37 PM, on the page with six sizes: "I think the idea is there", "the layout should be something like this, reworkable, adjustable, and everything". What he adds:
  1. **A mode for changing things**, as on iPhone and other systems: move, stretch, change things about a piece
  2. **Not wiggly.** Natural, with one "super subtle" hint that he is in it, the same in every room and place. "It's for me. I always would know"
  3. **What can be done there**: which operations and changes, how things move and stretch, what happens to each element in each size or format
  4. **What each size needs to know** is agreed with the data side and every room, as "a handoff or like a product from their team"

Seven finished layouts were refused, so don't offer him finished ones to pick from. What worked was a page where he does it himself.

## What he made

He never tapped "Keep this". The page remembers where he left it (`now/grid`, 3:34 PM today): Home, background "Room color", **all ten pieces at once**.

![His Home](his-home-jan1.png)

| Rows | Left | Right |
|---|---|---|
| 1 | The town, Line, under the clock | |
| 2 to 5 | Tess Short, This evening Short, Rain Square | Push A Tall |
| 6 | Stretch Short | To do Short |
| 7 | Tacos Short | Rooms Short |
| 8 | Book club Line | |

What I read from it, a guess: he wants a lot on one page, mostly small pieces with one or two that say more, two columns, and a picture on top. All but one of our ready layouts have fewer pieces than his. He changed nothing in the other rooms.

## What exists

- **Page**: https://claude.ai/artifact/V7HGKgpgS1xtpB4BDxCPAC , slug `e3a05e45-e52a-466c-bd94-eff098a5e6d5`, live version `1798753518-2700`. Updating the same one keeps his layout
- **Source**: `docs/design/boards/mix/` on `claude/project-thread-m2wt87`, three plain files and no build step. Copy in `/mnt/project-files/shared-ui/sizes/`. Sheet 452 in `sheets.md` has the grid, sizes and rules
- **In `grid.js`**: `SIZES`, `ROOMS` (the pieces and ready layouts), `solve` (picks the heights), `squeeze` (puts two neighbors in one row when it's too full), `spots`, `land` (where a carried piece goes), `parts` (how a piece looks in a size), `aim` (what moves where)
- **Checks** in `docs/design/boards/mix/checks/`: `fits.js` (every piece in every size, alone and with others, plus 455 layouts), `hands.js w|m|r` (drag, corner, pinch, undo, keep; computer, phone, Reduce Motion), `picture.js`. They read the files at `/home/user/wt`, so change that path. Nothing is half done, all of them passed on the last version

## What didn't work

- **78 wide columns with 14 between.** Words in two columns ran together. 72 with 22 is right
- **Choosing by the size asked for only.** "Large" was often refused. Letting small neighbors share a row fixed nearly all of it
- **A free row left at the top** looked like a mistake. It is shared out between the bands
- **Shrinking rows to fit** gave uneven tiny words. Now a row that can't be at least about 16 is left out
- **Comparing with the layout before the drag** made pieces jump. The place under the finger is worked out from what is shown now, and only after 16 points of movement
- **Rain drawn behind words** was noise. The evening's line gets wavy where it rains instead
- **Matching repeats by name.** It misses facts that go by two names. Facts need ids, see below

## What I would change next

1. **There is no mode yet.** On the page a tap selects and a drag moves at once. In the app a tap opens a thing's page and a hold means done or start, so neither is free. Holding an empty spot is free, and it is what iPhone does
2. **The hint.** Ideas that keep to his rules (no boxes, no wiggle, nothing faint behind words): everything settles down by a hair and the colors behind the pieces draw slightly apart, so he sees where each one ends; leaving, they melt together again. The corner mark on a chosen piece is today's only hint and may be enough
3. **Dimming the others** when a piece is chosen is too strong for "super subtle"
4. **Stretching snaps.** The piece should follow the finger and settle into the nearest size, its words changing on the way
5. **Operations to try**: move, stretch, trade places, put in, take out, several pieces in one place turned like his scroll wheel, what a piece says first, Undo for 10 seconds, and all of it by asking Tess. Everything also needs a visible or spoken way
6. **A piece with little to say** shouldn't be offered in Large
7. **Sizes change only in the mode.** His rule of Oct 23 and 25: places stay, only their content changes
8. **Largest text and VoiceOver** aren't tried on the grid at all

## What the rooms and the data side hand over

The data layers thread drafted it on Dec 31: one list of facts per thing, most useful first, each with an id, and the size decides how far down it is read (`/mnt/project-files/data-layers/sizes/README.md`, `deal.js` runs it). That is very close to the "product from their team" he asks for. Still open there: lists for Routines, Money and Weather, and how many facts each size holds for each kind of piece.

Walls that hold for any piece that can move between rooms: no money on Home. Health, calendar, body, calories, location and money never reach the phone's own widgets, backups or logs.

Training already drew its workout on this grid: https://claude.ai/artifact/VEVQvh74G8U2Tn7fb5vsLJ

## Sheet numbers

452 is the last one used. The layout thread can take 460 to 499, UI and UX goes on from 453, so the numbers never clash. Send me the text and I'll put it in `sheets.md`, or keep your own list and I'll link to it.
