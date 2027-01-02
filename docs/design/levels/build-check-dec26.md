# Built pages against the design, Dec 26

Checked frame by frame from four simulator recordings with sample data: `watch-small.mp4`, `purse-small.mp4`, `galley.mp4`, `log.mp4`. Positions are in points on the 402 x 874 screen, measured from the frames and from the board (v118). The code named here is `claude/project-thread-glqazw` at 28089901. Galley and Log were recorded in the morning, so some points may already be fixed.

**Must** means before the next phone build. **Next** can follow it. Left out as already known: Galley's double cooking time and short recipe names, and the repeated notes on the Log's wall.

The frame itself is right in all four rooms: title, nav word, door title, keystone slot, caption, facts and foot sit within 2 pt of the board. Captions follow the door, and level 1 to level 2 is clean.

## Every room

| | Time | The design | The build |
|---|---|---|---|
| **Must 1** | Log 20.1, Galley 18.9, Purse 27.5, Watch 12.0, and on the way in at Log 10.5, Galley 9.2, Purse 13.7, Watch 14.7 | No cards, ever. Words leave and arrive on the bare page | Between the landing and a door, every block turns into a tinted rounded card for about 0.3 s, a full lilac one in the Log (E6DAE9). It is `wash(_:)` in `ShellView.swift`. Delete it. Sheet 283 asked for a tint there; this ruling replaces it |
| **Must 2** | Purse 5.9 to 9.05, Galley 7.4 to 9.05, Watch 3.8 to 4.4, Log 8.4 to 8.75 | Home to a room takes under a second and never stops | It stands still halfway: 3.1 s in Purse, 1.7 in Galley, 0.6 in Watch, 0.35 in Log. Half-faded Home words stay on screen the whole time. The simulator can add to it, so time it on the phone. The room's data should be ready before Home starts to leave |
| **Must 3** | Galley 6.9 to 7.3, Log 7.9 to 8.3, Purse 5.7 to 9.5 | One dial, on the right. Two pages never show through each other | A second blurred dial appears in the middle, cut mid-word ("Groce", "All"), over Home's summary line. The room's summary is drawn over Home's ("Sat Black bean" on "Weekend, edited"). In Purse the words break up ("6: 0 pm", "ack b a tacos"). Home has to be gone before the room's words arrive |
| **Must 4** | Galley 12.3, 18.8, 21.6. Log 10.5, 20.0. Watch 6.2 | The old verb and its object leave together, then the new pair arrives together | The new object is printed on top of the old one ("to Recipes" on "Black bean"), then stands alone with no verb for about 0.35 s. Move the verb and its object as one |
| **Must 5** | all door pages | A row's value sits on the same line as its title | The value is 8 to 10 pt lower whenever the row has a sub line (Groceries: title 506 to 519, its 320 at 516 to 529). Rows with no sub are right. Center the value on the title, not on the row |
| **Must 6** | all door pages | The first row is mostly room color: 58% room, 42% ink | It is the other way round, so it reads as black. `RankedLayout.firstRowInk` should be 0.42. Sheet 284's wording was unclear and is fixed |
| **Must 7** | all rooms | Tess has eyes and wears the room's own color | She loses her eyes on leaving Home, and she is neon (hot pink in the Watch, bright green in the Purse). `Choice.tessHasEyes` is Off by default: turn it on. Use the room's color for her body, plum 8E4A78 and green 3F7A62 |
| Next 8 | Watch 11.7, Galley 19.2 to 19.9, Purse 27.8 | The drawing leaves the keystone after the old page is gone | It starts early and crosses words: the bird sits on "6:40", the ticket covers "drained" and the caption's last letters, and a dot flies across the chart. Start it once the page is clear, and take it around the words |
| Next 9 | Watch 13, Galley 20, Purse 11 | The landing's small header is in the room's color, the drawing has color (a plum bird, a pink flower, a cream ticket) | The header is gray and the drawing is a thin outline. He dislikes fine-line drawings |
| Next 10 | Galley and Log 0 to 5 | Home opens on its own page color, with everything in place | A blank cream screen for about 4 s, then a white page with the mosaic jammed against the top edge, then it drops into place |

## Watch

| | Time | The design | The build |
|---|---|---|---|
| **Must 1** | 12.8 to 14.5 | One answer to "what's next", and counts that agree | The landing says "Push A, 2 to tend", then "Push Day A, 6:10 pm", then "3 to tend, 1 to begin again", then "Today 4". Home and Today both say Tidy at 6:40 is next. Take all of them from the Today door's own list |
| **Must 2** | 4.8, 15.2 | A thirsty row says when it was last done ("Last time on Tuesday") | "Every week", on every thirsty row |
| **Must 3** | 15.2 | At most one or two thirsty things. Sample data he would believe | Six wine rows in a row, then "Leg Day A" with no value. Push A and Push Day A, and Legs A and Leg Day A, are the same workout twice. Fix the sample data, and give every row a value |
| **Must 4** | 13 | The big line is in the room's color | "Push Day A" is black |
| Next 5 | 7.2 | A past day he didn't do it says "rested", in ink 3 | Monday and Thursday are blank, as if they were still to come |
| Next 6 | 7.2 | The third fact is "next" | "usually", the same as the row under it |
| Next 7 | 7.2 | Foot: "Water", "mark it read" | "Water", "Read" |
| Next 8 | 4.8 | "Tended at 7:10 am" | "Tended at 7:10", at 6:10 in the evening |
| Next 9 | 7.2 | A line under the facts when there is something to say (weather, or its state) | Nothing here, so 100 pt are empty. Fine for Read; check it shows for a thirsty one |

## Purse

| | Time | The design | The build |
|---|---|---|---|
| **Must 1** | 9.6 on, and 9.1 | The dashed line ends where "Closes at" says | The chart says "heading up at this pace" with a rising dash. "Closes at" says about 970, down from 2,664. `PurseChart` makes its own forecast by spreading his pay over the month (`running + pace`). Use Core's `MoneyPlan` forecast for both |
| **Must 2** | 14.4 to 32.8 | The chart follows the door: Kinds shows a kind, Groceries shows its own index, Saving shows savings | It stays on YOU, MONTH at every door and level, while the captions talk about other lines. If a door has no index yet, its caption is "Nothing on the chart yet" |
| **Must 3** | 18.4 | Every amount says "about", in the list of spends too | "86", "78", "64", "91" with no "about" |
| **Must 4** | 9.1 | Home, then the landing | Rows of This month ("Still yours", "Closes at") are drawn over Home's Groceries, then the landing replaces them. Two moves are running at once |
| **Must 5** | 9.6 | The big number is in the room's color | Black |
| **Must 6** | 32.8 | "One month of basics" | "1 months of basics". Already fixed in 28089901, so just make sure the build has it |
| Next 7 | 14.4 | Kinds wear their colors: food ochre, home clay, going out slate | All black. Coffee, Groceries, Lunch and Dinner are all food, so they are ochre |
| Next 8 | 32.8 | Japan in gold, "Two thirds there, for spring" | Dark green, "67 percent there, for May" |
| Next 9 | 18.4 | What each spend was ("Dinner with Sam", "Coffee beans") | "Groceries" four times under the title Groceries. The sample spends need notes, and a spend with no note should show its place or time instead of the kind's own name |
| Next 10 | 9.6 | The left list has values: Still yours, Closing at, Pace | "2 indices, Month, Spend", which says nothing he can use |

## Galley

| | Time | The design | The build |
|---|---|---|---|
| **Must 1** | 12.8 | Three facts: 25 min time, 8 of 8 here, 2 serves | Two. The time is missing, so the first number is "0" |
| **Must 2** | 9.6 | Every recipe has its minutes and one line on what's here or missing | Tacos has neither, and Home, the rail and tonight's plan are all about it |
| **Must 3** | 9.6 and 12.8 | The caption is true of the rail | "A ticket prints for each one you can make" sits over tacos, and the Tacos page says 0 of 6 things are here. Say "need all 6" on the row, and print the ticket because it's tonight's |
| Next 4 | 9.6 | The line under Recipes: "4 you can make now" | "3 saved" |
| Next 5 | 12.8 | "8" over "of 8 here" | "0 of 6" over "here" |
| Next 6 | 8.8 on | A metal rail across the top, each ticket held by a clip with a soft shadow, up to four tickets | A hairline that shows only in the gap, flat tickets, and two tickets with a lot of empty paper |
| Next 7 | 20 | The left list has values: You have, Time | "Sat Black bean, Mon Sheet-pan", cut short |
| Next 8 | 23.2 | A row's sub is worth reading | Freezer and Shelf show a bare "0". Say "Nothing in it" |

## Log

| | Time | The design | The build |
|---|---|---|---|
| **Must 1** | 8.8 to 10.4 | The wall's own words arrive on the page color | Gray bands slide in behind the words, and a gray smear stays under the last row for 1.5 s. The reveal is painting a gray background; it should be clear |
| **Must 2** | 8.8 to 9.9, and 20.6 on | The dial holds the Log's doors: All notes, Ideas, From Tess, Voice memos, Pinned, Mentions, Private, Archive | On the way in it shows Home's doors ("Log, Purse"), printed over "All notes". At rest it has one door, so there is nothing to turn. Add every door the store can answer today |
| **Must 3** | 8.8 on | Whole words and whole lines | "Bench Press comes", "Written 7 h", "Newest 7 h". Write "7 hours ago", and cut a title only at the end of a phrase |
| **Must 4** | 11.2 | A sub says what the note is and why it matters ("A list, 8 left, due Friday"), at 13 pt | Three of the five are the note's first line cut off with "...", and those are smaller than the others. Say "A note, 18 words" until there is something better |
| **Must 5** | 8.8 and 11.2 | The count in the dial is the count on the page | "All notes 4", then "7 notes" |
| **Must 6** | 8.8 | The big line is in the note's color from the wall | "WEEKEND" is black |
| Next 7 | 14.4 | The note's body starts after its title | "Sleep is training too" is the title and again the first line |
| Next 8 | 11.2 | Times that tell notes apart: "noon", "9:12", "Mon", "Oct 19" | Every row says 10:51. Spread the sample notes over a few days |
| Next 9 | 7.2 | The Log is one violet, 5B2277 | Home's dial shows it in a bluer violet than the room's title |

## What the recordings don't show

Not checked: dark look, Reduce Motion, larger text, swiping the door title, Water and Undo, a private note or spend, This month at rest, Investing, Debts and Mine, a list note, and Groceries, Tonight and Leftovers in the Galley. One recording of each room in the dark look, with a swipe across the door titles, would cover most of it.
