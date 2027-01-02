# Built pages against the design, third check, Dec 29

The `check3-` recordings of 913df673: dark, large text and Reduce Motion, plus the extra doors, Water and swipes. Compared with `build-check-dec26.md` and `build-check-2-dec26.md`. The branch for the phone build, `claude/project-thread-qgvawu`, already has 913df673 and also changes how rooms open (7b40b8c2) and how Purse loads (abee3b51). No recording shows those two yet.

## Holds the phone build

| | Where | What's wrong | Fix |
|---|---|---|---|
| **1** | `water` 29 to the end | Water draws the tree far too tall. Green stripes run the full height of the picture with a big white ring across it. They stay after Undo, on the other side | `RoutinesWoodlandScene.swift`: the picture's clock is standing still, so the time since the tap is negative and the spring grows without limit (line 508). Draw the bloom only when that time is 0 or more, and find out why the clock stands still. The clouds don't move in any of these recordings |

## Holds it unless the combined recordings show it gone

Both are in these recordings. Builder A's branch has the changes meant for them.

| | Where | What's wrong |
|---|---|---|
| **2** | `dark-debts` 7 to 11.4, `dark-mine` 7 to 11, `dark-purse` 5.7 to 8.3 | Home stops for 2.6 to 4.4 s on the way into Purse, with a blurred second dial printed over "Weekend, edited at 6:36 am", or Purse's "28 spends so far" printed over "Black bean tacos" |
| **3** | `reduce-motion-purse` 6.6 to 8.4 | With Reduce Motion, Home's words jump to the room's places and wait there: "Black bean tacos" sits on the mosaic's edge, "Weekend, edited" runs to the edge of the screen. It should be one short cross-fade |

The tinted cards, the Log's gray bands, the foot's overlapping words and Tess without eyes are also still in these recordings. The same commit is meant to fix them, so check them in the combined ones.

## The nine items

All nine are fixed.

1. Every Watch row has a value. "Thursd" and "Saturd" show in the clips from the commit before; 913df673 cuts days to three letters
2. The Recipes caption is "Open one to see what it needs"
3. French toast says "Need banana"
4. Home and the Watch both say Push A at 6:25
5. Pull B says "Last time on Nov 29"
6. Tacos says "Need avocado and lime", which matches the Pantry
7. Saving, Debts, Mine and Investing say "Nothing on the chart yet" once, with nothing in the slot
8. This month has its caption when it opens from Home
9. "Sheet-pan chicken and vegetables" is whole

From the first list, the time on the recipe's own page is still unseen. The tap opened the full recipe page, not the level 2 page.

## For the next build

- **Full recipe page** (`dark-galley` 9): still the old look. The line under the title is violet, Cook has an underline, and Tess isn't there. It needs a sheet
- **Large text, Home** (`large-home` 3): "Settings" starts 3 pt from the edge and touches the grid mark. Keep 16 pt and a gap of 12
- **Large text, landings**: the foot shows only its verb ("Plant", "Log"), and the dial loses the word above. "Newest 11 hours ago" ends 10 pt from "All notes". Drop the header line first, not the foot's object
- **Packing** (`dark-log` 14): "adapter" is cut through the middle by the foot. Show six whole rows, then scroll
- **Dark** (`dark-log` 14, `dark-galley` 9): the unchecked ticks and the 1 and 3 beside "serves" nearly disappear. Bring both to ink 3
- **Debts**: "about 0" should be "0"
- **Investing, From Tess, Pinned**: "Nothing here yet" is on the page twice. Keep the one under the title
- **A note's page** (`dark-log` 9): "Weekend" is the title and again the first line
- **Left from last time**: the four notes against seven, "1 to tend" above "3 to tend", and every sample note at the same time

## Fine

Dark holds up in every room: titles, values and the word wall are easy to read. The new wall shows each note once. Swiping between doors works in all four rooms, and Undo puts the count and the week back.
