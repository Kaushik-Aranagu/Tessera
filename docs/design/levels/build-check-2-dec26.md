# Built pages against the design, second check, Dec 26

`rooms.mp4`, light look and normal text only, checked against the must-fix lists in `build-check-dec26.md`. The code named is fe00b97f. Purse at 49 still shows the caption that fe00b97f changes, so the recording was made just before that commit.

Left out, waiting for Builder A's recordings: the card flash, the freeze from Home, pages showing through each other, the foot, Tess's eyes, the Log's gray bands, Purse's rows over Home, and the word wall.

## The first lists

| Item | Now |
|---|---|
| Every room 5, values on the title's line | Fixed. They share a baseline in all four rooms |
| Every room 6, first row's color | Fixed (`firstRowInk` 0.42) |
| Watch 1, one answer to what's next | Fixed inside the Watch: Push A at 6:25 everywhere, 4 to go. Home still disagrees, see new 1 |
| Watch 2, when a thirsty one was last done | Not fixed. The words are there, but they're wrong, see new 2 |
| Watch 3, sample workouts | Partly. No repeats and one thirsty row. Legs B, Pull A, Legs A and Push B still have no value, and Push B has no sub |
| Watch 4, big line's color | Fixed |
| Purse 1, one forecast | Fixed. The dashes fall, as Closes at does |
| Purse 2, chart follows the door | Fixed for Kinds and Groceries. Saving is not, see new 4 |
| Purse 3, "about" in the list of spends | Fixed |
| Purse 5, big number's color | Fixed |
| Purse 6, "1 months" | Fixed. "One month" is better, and can wait |
| Galley 1, the time on the Tacos page | Not shown. The recording never opens a recipe |
| Galley 2, a line under every recipe | Fixed for tacos. French toast has none (69) |
| Galley 3, a caption that's true of the rail | Not fixed. "A ticket prints for each one you can make" is still over a taco ticket he can't make |
| Log 2, the dial's doors | Fixed at rest: All notes, From Tess, Pinned, Mentions, and Private when there is one. Ideas, Voice memos and Archive can wait for the store |
| Log 3, cut-off words | Fixed |
| Log 4, subs | Fixed. Leaving the house and Gym bag have none, which can wait |
| Log 5, the counts | Fixed: 7 and 7 |
| Log 6, big line's color | Fixed |

## New, must fix before the phone build

| | Time | The design | The build |
|---|---|---|---|
| **1** | 24 against 7.8 and 12 | One time for one workout | Home says Legs A at 6:15 and Push A at 6:30. The Watch says Push A at 6:25, and lists Legs A with no time. Home should read the same list as the Today door |
| **2** | 12 | "Last time on Tuesday" means this past Tuesday | Pull B says "Last time on Thursday". In the sample data that was November 26, a month ago. `WatchPages.swift:204` prints only the weekday. Past six days, print the date: "Last time on Nov 26". The Read page's "Last time" row (line 127) has the same fault |
| **3** | 64, 69 against 75 | What a recipe needs matches the Pantry | Tacos says "Need all 6". The Pantry has the avocado, lime, black beans, salsa and corn tortillas, so only cilantro is missing. `here` in `GalleyPages.swift:102` comes out as 0. Say "Need cilantro, avocado and lime low" |
| **4** | 49 to 59 | A door with no line says it once, in the caption: "Nothing on the chart yet" | Saving says "Not set up yet" twice and "NOT SET UP" once, over a bare row of dates, while the page below says "On plan" with three savings. Leave the slot's words out and keep the caption |
| **5** | 28.8 to 31 | This month's caption: "Across for a category, up and down for an index" | No caption at all when the door opens straight from Home |
| **6** | 69 | A title is never cut | "Sheet-pan chicken and vege…". Wrap it to two lines, as Tonight does with tacos, or let it shrink to 17 pt first |

## New, can wait

- Log 88: "4 notes today" beside "All notes 7", with all seven at 1:56. Lists aren't counted. Say "4 notes, 3 lists today", and spread the sample times
- Watch 7.8: "2 to tend" (this evening) sits above "4 to tend" (today). Say "2 this evening"
- Galley 75: "Tickets on the rail are what you can cook" has the same fault as Galley 3
- Purse 37 to 41: the names beside the chart change when Groceries opens (Badminton goes, Dinner comes). Keep the list as it was

## Not recorded

Dark, large text and Reduce Motion are missing for all four rooms. So are a swipe across the door titles, a recipe page, a note's page and a list's page, Water with Undo, Investing, Debts and Mine, and Groceries and Leftovers in the Galley.
