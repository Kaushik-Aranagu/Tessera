# Watch, Level 1 and Level 2: what still differs from the board

Checked on Dec 26 against Builder A's `ios/deck-levels` at 4b27a3c4 (the root shell, where the Watch is `WatchRoomContent` with `WatchRoomDriver`). The engine was checked on `ios/tess-status` at the head of the first build. This is for Builder B. The contract is sheet 284 (`docs/design/levels-284.md`), and what changed on the board this round is sheet 392. The board is https://claude.ai/artifact/Tq1KkB6diZUzCjV6xp98Xp v115: open the Watch, turn the dial, tap a door, then tap Walk or Journal.

## Where it stands

- The Watch sits in the root shell. The woodland stays live and untouched when a door opens, which is right. Tess is there at every level
- Level 1 is a plain `.list`: a name and "To tend today", "Done today" or "Resting today"
- There is no level 2. A row tap opens the old object page as a sheet
- Mind, Home and Across the lake are always empty

## Three things underneath to fix first

The pages can't be true until these are.

1. **Water writes nothing.** `WatchActions.watered` only says "Walk, watered". Holding a tree, the foot's Water and swipe right must all run `TendRoutine` (Core has it: once a day, and it ends a pause), with one 10 s Undo. Today swipe right opens the page, but the house rule is that right means Done
2. **The Watch only counts workouts.** `RoutinesFront` builds each routine's days from finished workouts, so a tended Journal never grows. Add `RestBook.tendedDays(of:)` to the workout days, for `runDays`, `doneAt`, `lastRun` and the usual time
3. **A planted routine never appears.**
   - `RoutinesFront` keeps only routines that pass `canStart`, which means they have exercises. Planting "Journal" makes a tree nobody sees. Show every routine
   - The Plant word runs `CreateRoutine` plus `AddRoutineToPlan`, which gives no rhythm and no grove. Use `PlantRoutine`, and don't put a Watch routine in the training plan
   - Planting still uses a system alert with a text field. Type it in the app's own line at the foot instead, the one Ask uses (`BottomChrome`)

## The frame

4. **Kit.** Level 1 uses `RankedPage`, not `.list`. Level 2 uses `ItemPage` on the shell's level 2 route, not a sheet. The kit-wide fixes in `deck-checklist.md` apply here too (units, settle)
5. **Nav word.** "Doors" at level 1 and the door's name at level 2. Today it reads "Watch"
6. **Door title.** The name is ink, not the room color, over its line at 15 pt in ink 2. Across goes to the next door
7. **Five doors, not six.** Today, Body, Mind, Home, Across the lake, as in the landing contract. Drop Fruit from the dial. A routine in fruit says so in its sub line ("In fruit, tonight at 9")
8. **Captions.** Each door has its own, at both levels. A tapped tree still names itself there, then the caption eases back

   | Door | Caption |
   |---|---|
   | Today | "Hold a tree to water it" |
   | Body | "Each tree is one routine" |
   | Mind | "Thirsty trees lean, they never wither" |
   | Home | "The grove by the house is Home" |
   | Across the lake | "Weekly trees grow across the lake" |

   The Home and lake captions wait until the woodland really puts those trees there. Until then, use Today's
9. **Foot, level 1.** "Plant", then "Ask" with "Tess about {door}". Plant stays put, and only its object eases as the door turns:
   - Today: "a routine for today"
   - Body, Mind, Home: "a routine in {door}", planted in that grove
   - Across the lake: "a routine across the lake", planted weekly

## The doors (level 1)

10. **Which routine goes where:**
    - Body, Mind and Home come from the routine's `grove` field. Empty reads as Body
    - Across the lake is every weekly routine, those with fixed weekdays or a weekly rhythm. They also stay in their grove
    - Today is what's due today, plus what's already done today
11. **Order.** What's left comes first, then what's done:
    - the next one by its usual time;
    - then anything thirsty;
    - then the rest by time;
    - then done;
    - then automatic.

    Past seven rows, the last row is "N more"
12. **Rows** (title, sub, value). Values are Outfit Light and stay ink

    | State | Sub | Value | Title color |
    |---|---|---|---|
    | Next, or due later | "Around 6, 20 min" | its usual time, "6:00" | ink, or the first row's plum mixed with ink |
    | Thirsty | "Last line on Wednesday" | "thirsty" | wine |
    | Done today | "Tended at 8 am" | "done" | green |
    | Not today | "Thursdays" | "Thu" | ink |
    | Paused | "Resting until Monday" | "rests" | slate |
    | Automatic | "Ran at 4 am" | "auto" | slate |

    - Thirsty is `isWithering` or `isBare`. The sub says when it was last done, never how many days were missed. Its noun is the routine's own ("Last walk on Tuesday"), or "Last time on Tuesday" when unsure
    - With no usual time yet, leave the time out and let the sub say its rhythm ("Every evening", "Every day")
    - A private routine reads "Private routine" with no sub and no value
13. **Lines under the Door title:**
    - Today: "3 tended, 4 to go". It counts the rows on the page, so the two always agree. All done: "All tended today". Nothing due: "Quiet day"
    - Body, Mind, Home: the one thing that matters most there. Thirsty first ("Journal is thirsty"), then next ("Walk is next"), then "All tended today"
    - Across the lake: "3 weekly, Badminton is next"
    - An empty door: "Nothing planted here yet", with Plant ready at the foot

## The routine's page (level 2)

14. **Title.** The routine's name over where it lives and its rhythm: "Body, every evening". Across goes to the next routine in the door
15. **Facts, three columns:**
    - Walk: "20 min" today (its usual length, in plum), "5" this week, "6:00 pm" next
    - Journal, when thirsty: "1" line is enough, "3" this week, "Wed" last line
    - "This week" always equals the tended days shown right below it
    - Unknown shows "—"
16. **Body: the `week` kind**, new next to `SetsBody` in the kit. From the top:
    - **Seven columns, Monday first.** The day is Figtree 600 13 pt in ink 2, with its word 6 pt below at 12 pt. "tended" is green, "rested" is ink 3, and "today" with its day name is plum at 600. If today is already done, its word is "tended" in green. Days still ahead show only their name
    - **Three plain facts**, 14 pt below, in 44 pt rows. The label is 14 pt in ink 2, 78 pt wide, and the words are 17 pt in ink:
      - "Last time": "Yesterday, 6:10 pm"
      - "Usually": "Around 6, 20 min"
      - "In all": "64 days, a tree" (the total ever, and the stage in `stageWords`)

      Leave out any row with no answer yet
    - **One line**, 12 pt below, 15/22 in ink 2, no full stop. The weather if it matters ("Rain from 7 tonight, go before 6:30"), else its state ("Thirsty, not lost, one line waters it"), else nothing
    - Never "missed" or "failed", and never a run of days
17. **Foot:**
    - to do: "Water" with "mark it walked" (or "write one line"), then "Pause" with "today, nothing is lost". A routine with steps leads with "Begin" (hold), then Water, then Pause
    - done today: "Ask" with "Tess about {name}", then "Pause" with "tomorrow"
    - paused: "Resume" with the routine's name

    Pause here writes the engine's routine rest for this one routine. The landing's Pause is a phone-only marker for the whole day, and stays that way
18. **When Water is tapped on this page,** the tree above rains and springs as it does on a hold, today's word turns from "today" to "tended", and "this week" rolls up by one. Undo runs all three back. Reduce Motion: the words change in place
19. **A private routine** has no level 2 yet. Its row opens the object page it opens today

## Needs from Core

- `PlantRoutine` takes no grove. Add an optional one, so planting from Mind lands in Mind
- The usual time and length read workouts only. They need to read tended runs too (`RoutineRun.doneAt`). Length has no source for a tend, so "20 min" shows only when the routine has steps with minutes or past workouts
- Nothing says a routine is automatic (Backup). Leave that row out until there's a fact for it
- Sample data needs Journal, Read, Stretch and Tidy with a few weeks of tended runs, since sample data stays on until production
