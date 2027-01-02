# Deck, Level 1 and Level 2: what still differs from the board

Checked on Oct 28 against `ios/deck-levels` at b4d689dd. The contract is sheet 284 (`docs/design/levels-284.md`).
The board is https://claude.ai/artifact/Tq1KkB6diZUzCjV6xp98Xp v112: open the Deck, turn the dial and tap a door, then tap a row. Most of it already matches: the frame, the rank weights, the title sizes, the first row's color, gold bests, the facts row and the sets body. The list below is what's left, roughly in the order he would notice it.

## Fix before it goes on his phone

1. **Two stray files are committed.** `Features/Home/DeckRoomContent.swift-E` and `Features/Landing/Kit/ItemBodies.swift-E` are backups left by `sed -i -E` on macOS (BSD sed takes `-E` as the backup suffix). Delete them, and use `sed -i '' -E` from now on
2. **Each door has its own caption.** At level 1 and 2 the caption is the door's keystone hint, not the landing's. It eases to the new door's words when the Door title turns (315): never a swap
   - Today: "The board keeps what you chalk on it"
   - This week: "Swipe fast left on the board to wipe it"
   - Library: "Hold a name on the board to see it"
   - Bests: "Bests are written in gold"
   - Plan: "Drag on the board to write"
3. **The foot changes with the level.** Today all three levels show the landing's Start, Log and Rest
   - Level 1: "Add" with "to {door}", then "Ask" with "Tess about {door}". The object follows the door as it turns (316). Only the object eases over, and the verb stays put
   - Level 2: the item's own verbs. For a lift: "Start" (hold) with "set 1, 185 lb", then "Swap" with "for dumbbells". For a row with no page of its own: "Open" with its name, then "Ask" with "Tess about {name}"
   - When the verbs change between items, the old action word leaves left (0.2 s) and the new one comes in from the right (0.32 s, starting 0.14 s later). When the verbs are the same, only the object eases over
4. **Tess stays at the foot on every level.** The screens set `.tess: nil` at levels 1 and 2. Sheet 284's frame keeps her bottom-right everywhere
5. **"BW" is jargon.** A bodyweight value reads "Body", the way the board's Dips row does

## This week

6. The week runs Monday first, the house rule, and not from today. It lists only the days with something on them, a workout done or one planned. Empty days are left out, and nothing ever says missed
7. Today's row is titled "Today", not its weekday name
8. Each row has a value:
   - done days: the workout's minutes ("50 min");
   - today: its start time ("6:30");
   - a planned day: "Plan".
   The sub line names the workout: "Push B, done" for a done day, "Push A" for today, "Pull B" for a planned day. It names the workout, not one lift ("Trained, Bench")
9. The Door title's line is "3 of 5 done": the workouts done, out of the ones the week plans. It is not "3 trained"

## Library

10. On the board, Library lists workouts, not lifts. Each row is a routine:
    - title: the routine's name ("Push A");
    - sub: its lifts ("Bench, press, row, dips");
    - value: its usual minutes ("45 min").
    A new one is in gold ("Hill sprints", with "New" as the first word of its sub), and a private one is "Private workout" with "Kept on the phone". The line is "28 workouts in 6 kinds". The lifts with their bests already live under Bests
    - If the routines and their kinds aren't in one place yet, say so and keep the lift list for now. This is the biggest change on the list

## Bests

11. The line counts the new bests since the plan's block began ("3 new since Oct 1"). It is not "N lifts"
12. A best from the last month says how long ago in words ("5 reps, three weeks ago"). Older ones keep the date ("3 reps, Oct 9")

## Plan

13. On the board, Plan is about the block, not the routines:
    - "This block": "Strength, 6 weeks", "5 of 6"
    - "Next week": "Deload, lighter", "Nov 2"
    - "New block": "Hypertrophy", "Nov 9"
    - "Goal": "Bench 225 by spring", "225 lb"
    The line is "Week 5 of 6, then a deload"
    - If Core has no block, deload or goal facts yet, keep the routines and tell Core what's missing. Don't make these rows up

## Item page (a lift)

14. The Item title's line says where the lift sits ("Push A, first lift"), not the next set. The next set is already in the room color in the body
15. The sets body:
    - one warm-up row, as on the board ("Warm-up", "95 lb, 10"), not two ramp rows. If the two-row ramp is a deliberate seam until Core prescribes warm-ups, keep it and say so in the sheet;
    - rows written "185 lb, 5", with a comma and never "×";
    - the note in words: "Last time: 180 lb, 4 sets of 5". Not "80 kg × 5, 5, 5, 4". When the reps differ, list them: "180 lb, 5, 5, 5 and 4"
16. A missing fact shows "—", as the board does, not "None" in the number's place

## Polish (small)

17. Row values stay ink, as on the board, whatever the row's state. Only the title takes the first row's mixed color or a state color (done green, best gold, and so on). Two big things on a row never share a color
18. A value's unit is half the value's size (0.41 of the title, not 0.5), with a 10 pt floor, in the value's own font and ink (Outfit Light). It is not Figtree in ink 2. That is the units rule
19. Rows settle in from 8 pt above with a 2 pt blur that clears (0.38 s, 45 ms apart). Today they come from 10 pt with no blur. The same goes for the facts and the body on the item page
20. A private row's title is ink like any other row. It is set apart only by its words ("Private workout", "Kept on the phone")

## The pages that still open an old one (added Dec 26, sheets 401 to 406)

Checked against `claude/project-thread-qgvawu` at 0f3b636d. The board is the same link, under "Deck, the missing pages (401 to 406)". Every page keeps the level frame (284): the title, the chalkboard, the caption, the block and the foot stay where they are. Nothing here opens an old page.

### Four rulings first

- **A lift has one page**, whichever door opened it. Only the nav word, the caption and its neighbors on a swipe differ. A best that isn't a lift (5 k) shows its last times in place of sets
- **Muscles are words.** Today's line names the two with the most sets ("Push A, chest and triceps, 45 min"). A routine and a day name up to three ("Works chest, triceps and shoulders"). The muscle figure stays on the sheet a long press opens. A private workout names none
- **Tess's line about today** is what she says when he touches her on the Deck's landing or on Today. If he has to act on it, it goes in Needs
- **Where he trains** is the third word at Today's foot: "Train", "at the gym". A tap turns it to "at home"

### 401: a routine

- Title "Push A", line "Works chest, triceps and shoulders". Facts: usual minutes, sets, last time ("Oct 16", or "—" if never)
- Body: its lifts in order, sharing the 292 pt with weights 1.5, 1.2, 1.05, 1, .94, .88, .84, .8. Sub "4 sets of 5", value the next weight ("185 lb"), "Body", or "New" in gold for a lift he has never done. More than eight scroll, at the size of the eighth
- A tap on a lift opens its page with the routine's name as the nav word, and a swipe on the title goes to the next lift of this routine. Back returns here
- Foot: "Start" (hold), "Push A, about 45 min"; "Change", "lifts, sets or order"; "Ask"

**Changing it** happens in the same block, with no sheet and no form:

- Each lift takes one line: its name, then sets, reps and weight in the room's color. Each is a word he turns: drag it up or down 22 pt a step, or tap it to go one on. Its neighbors show above and below at half strength, 10 pt at the smallest. With six lifts or more they show only on the word he is touching
- Weights step by 5 lb, sets go 1 to 6, reps 1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20. The minutes and sets in the facts roll as he turns
- Drag a name left past 56 pt to take the lift out ("Dips, taken out", Undo 10 s). Hold a name and drag to move it
- The last line is "Add a lift", which opens the wheel (404) and comes back with the lift in place, 3 sets of 10 unless he has done it before, then as last time
- Foot: "Done", "keep the changes"; "Say", "what to change". Done writes everything as one change with one Undo ("Push A, changed"). Leaving without Done keeps it too: his work is never thrown away
- Core has these: `EditSlot`, `AddSlot`, `RemoveSlot`, `MoveSlot`, `SwapSlotExercise`, `RenameObject`. They have to share one Undo. `EditSlot` has no weight: `targetWeight` lives on the workout's own entry, not on the routine's slot. Core needs a next weight on the slot that `EditSlot` can set. Until then the weight is plain ink and doesn't turn

### 402: a day of the week

- **Done:** title "Monday", line "Push B, 6:10 pm, chest and shoulders". Facts: minutes it took, sets, then "1 new best" in gold, or the heaviest lift when there was none
- Body: each lift with the weight and the reps set by set ("8, 8 and 7"). A lift with a new best has its name in gold and says "a new best". When the weight changed between sets, the value is the heaviest and the sub says it all ("185 lb, 5 and 5, then 180 lb, 5"). Last, what he said about it, if he said anything
- Foot: "Repeat", "Push B today"; "Fix", "a set"; "Ask". Repeat is `RepeatWorkout`. Fix turns the reps into words he turns, the same way as 401 (`EditSet`)
- **Planned:** the routine's page (401) with the day in its line ("Saturday, works back and biceps"). Foot: "Start" (hold), "Pull B today instead"; "Move", "to Sunday"; "Change"
- **Today's row** opens the routine's page
- Two workouts on one day are two rows on This week. A run or a walk has distance, time and pace as facts. A private one shows "Private workout" and its minutes, and nothing else

### 403: a lift he has never done

- Line "New to you, works rear shoulders". Facts: sets to try, reps, and best "—"
- Body: how to do it in one or two lines at Figtree 400 27/36, then "Set 1, You pick the weight" and "Set 2, The same, or a step up", then "Pick one you could lift 20 times. It is the start of your history"
- **Never show a weight nobody gave.** No zero, no guess
- When there is a moving picture, it takes the right 132 x 132 of the block at the top, and the words wrap at 210 pt. It plays once when the page opens and again on a tap. Reduce Motion shows its middle frame
- Foot: "Start" (hold), "set 1, you pick"; "Add", "to Push A"; "Ask", "Tess how to do it"
- After his first set the page is the ordinary lift page

### 404: the full list ("22 more")

- The block turns into a wheel in the same place, with the nav word back to the door. The row in focus is 32 pt bold in the room's color, with its sub and value. The others shrink away from it (0.70 next to it, then 0.06 less a row, 0.52 at the smallest) with up to 1 pt of blur and never below 62% ink
- Rows are 41 pt apart. The focus sits at the top of the block for the first row, 122 pt down in the middle of the list, and near the bottom for the last one, so the block never has a hole in it
- A drag turns it, a flick runs on, and it always stops on a row, with a light tick per row. A tap on a row brings it to focus; a tap on the focus opens it
- The title's line says which kind he is in ("Legs, 2 workouts") and rolls when that changes
- Foot: "Open", the row in focus; "Say", "its name", which turns the wheel to it
- Library is grouped by kind. This week goes back by week, newest first ("Oct 12 week, 4 workouts"). Bests are gold values, newest first. Plan and Today are in order
- Reduce Motion: no blur and no glide. VoiceOver: an adjustable list, one row a swipe

### 405: "Add"

The same wheel, titled with what he is adding, and "Add" at the foot with the row in focus. A long press on "Add" or "Say" takes it by voice.

| Door | Title | The wheel holds | Then |
|---|---|---|---|
| Today | Add to today | every lift, by part of the body, last done first | it goes to the end of today, with Undo |
| This week | What you did | his workouts | that workout as a day (402) with last time's numbers, all turnable. "Keep", "it on Wednesday". The day is a word he turns |
| Library | none, straight to a new workout | | the change page (401) with nothing in it: "Add the first lift". "Keep", "in your library"; "Say", "the lifts, all at once" |
| Bests | Add a best | every lift | its weight, reps and day as three big words he turns, starting one step above his best. The estimate rolls with them. "Keep", "110 lb for 5, yesterday" |
| Plan | Add to the week | his workouts | the day turns in the foot: "Add", "Pull B on Fridays". `AddRoutineToPlan` and `SetRoutineWeekdays` |

- **From Core:** a best he adds by hand. I found no action for it. It should be a set with a day and no workout, marked as typed in, so it counts in the bests and not in the week
- "Log" on the landing keeps the live log. Only these doors change

### 406: no routine yet

- "Pick a routine" and the Library door open the same page: "Nothing of yours yet, start from one of these". Four rows from `ReadyWorkouts`, the best fit for where he trains first, then "Make your own" in slate. The rest are one "N more" away
- A tap opens the routine's page (401) with "Keep", "in your library" first, then "Start" (hold) and "Change". Its lifts say "New"
- The chalkboard says "Pick a workout to begin" and "your week and your bests go up here". It doesn't show an empty week
- The first one he keeps chalks itself on the board, and the Library has its ordinary rows from then on, with "ready ones" as the last row

Probe: `docs/design/boards/r66/plk.js` (paper, black, Reduce Motion). The Library wheel on the board holds 12 of the 28. Not drawn on the board, so go by the words here: moving a lift by holding it, the moving picture, Fix on a day, the turning day under This week and Plan, and the week and Bests lists
