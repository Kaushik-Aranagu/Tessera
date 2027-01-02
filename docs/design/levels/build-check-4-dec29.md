# Check of the combined release build, Dec 29

The `release-64d84aff-` recordings: Home into each room, one page, and back. Compared with `build-check-3-dec29.md`. Light look only. Water had not been filmed yet.

## The three items from last time

- **Home to Purse**: fixed. The room is drawn 0.8 s after Home starts to leave (3.1 to 3.9 in `purse`), with nothing printed over anything else and no long stop
- **Home with Reduce Motion**: fixed. The words are in their places when they appear, going in and coming back (`purse-still`)
- **The woodland moves** again. **Lookout's sky is still, by design**: the app draws it as a picture, and only the drops at the opening and the sun move. A moving sky belongs with the centerpiece work

## Holds the build (words only)

**Settings says "Backed up" when there is no backup.** `settings` 3.5 to 5: "Backed up", "Last one yet", and "Backup yet" at the top. The line it reads is "No backup yet", and `SettingsLanding.brief` takes "No backup" as the first bold words, so any line counts as backed up. Say "Not backed up", then "Open to make one", and "No backup yet" at the top right (`cards` and `needs`, about line 290 to 306)

## Film again before trusting it

**Purse, This month** (`purse` 5 to 8) says "Nothing here yet" twice under 28 spends, with "Make one with Tess" as its caption and no "Log" at the foot. All three are what the page falls back to when it is given a door it doesn't know. The door's name in the code is `this month`, with a space, so the recording probably asked for another one (`-shellDoor month`). A tap on the dial passes the right name, so this is likely the recording and not the app. One tap on "This month" in the Purse settles it. If the tapped page is empty too, it holds the build.

## For the next build

| Room | What it shows | What it should be |
|---|---|---|
| Lookout | "No key yet" is dark ink on the dark sky and can hardly be read | The room's ink 2 |
| Lookout | Home's picture stays over 66° and "Rain" for about half a second on the way in (3.1 to 3.7) | The new words come in after the old picture has gone from under them |
| Lookout | "7 PM" on the Hours page, "7 pm" on the landing; two hours have no line under them | "7 pm" everywhere; every hour says its weather |
| Deck | The board's left column runs into the chalk edge: the M is covered, and the first letters of "Deadlift" and "Bench" are eaten | Move the writing in by 10 pt, clear of the edge |
| Deck | "Romanian 82.5" and "Barbell 67.5" are cut to a word that isn't the lift | The lift's own short name: "Romanian deadlift", "Row" |
| Deck | "Start" is pale at rest, so the room's main action looks switched off | Full blue at rest; it only empties and fills while he holds it |
| Deck | "Bench Press" is written six times on one landing | Each place says something different (the centerpiece work covers this) |
| Purse | With spends but no income, last month or bills, This month still becomes "Nothing here yet" (`PursePages.thisMonth`, from the code, not seen) | One row, "Spent", with the amount and the count, and keep "About X spent so far" |
| Galley | One dish on Tonight sits in the middle of an empty page | The dish at the top, then what it needs |
| Settings | "Colours", and the Claude page is mostly empty with "On" and no name beside it | "Colors"; "Asks Claude" beside "On" |

## Ruling: a watered tree stays where it stands

Now, watering a tree changes its rank, so it and several others swap places at once. A garden doesn't do that, and he finds a tree by where it is.

- **No tree moves because of something he did.** Watering, Undo, Pause and care change only that tree: the rain, the spring, the bloom, one more day of growth in its own place
- **Places are set once a day.** Rank the trees as they stood when the day began: what was due today, what needed care, and the days counted up to yesterday. Leave out `doneToday` and today's own run, because both change when he waters. The same holds for which 12 trees show
- **A new day** can bring a new order. It is already in place when the woodland first draws. If the woods are on screen when the day turns, wait until he next opens the Watch
- **A tree he plants** takes the next free place at the back, and springs up there. If all 12 are taken, it takes the last place. **One he removes** leaves its place empty until the next day
- **The front is still a hint, not a list.** What is left to do is said by the widget, the Today page and the count, so nothing is lost when a watered tree stays in front
- **Rows follow the same rule.** On the Today page a watered row stays where it is and only its word turns to "done". It goes below the rest the next time he opens the page
- **Reduce Motion**: the same, with no rain or spring
- Builder B: in `RoutinesWoodlandFacts.init(trees:)`, sort by a rank that ignores today, or keep the day's list of ids and sort by that. Tests: watering, then Undo, gives the same ids in the same order all the way through; so does a second watering; the next day's order may differ
