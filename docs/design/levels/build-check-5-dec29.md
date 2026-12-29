# Check of Builder B's fixes (267d8bbf), Dec 29

The `next-1` to `next-6` recordings, compared with `build-check-3` and `build-check-4`. All six are in the black look, so light has not been checked here. Lookout, the Deck and Settings' own page are not in them.

## Fix before the next phone build

1. **Launch**: the launch screen is brown (about `#15120C`) for 1 to 3 s, then Home is pure black, so the whole ground jumps. The launch screen takes the ground of the look he uses: `#000000` in dark, the paper color in light
2. **Purse, leaving Debts** (`next-5`, 10.5 to 10.7 s): "Debts not set up / Not set up yet" and "You dec… / Still yours…" are printed over each other above the chart. The old words go before the new ones come, never both
3. **Water, Journal's page** (`next-3`): "Today" still says "—" after watering. It changes in the same moment as the count (1 to 2) and Tuesday ("tended"), and goes back with Undo
4. **Large text, Home** (`next-6`): "Weekend, edited" is cut and its time is gone. If it doesn't fit whole, it says "Weekend" and keeps its time
5. **Large text, Log**: "Tap a word to open its note" touches the foot of the wall. 8 pt between them, or the caption goes at these sizes
6. **Undo**: follows the new ruling at the end of `docs/design/tess-built-rooms/sheets.md`. Water is already close to it

## Can wait

- **The full recipe page.** It works, so it doesn't hold the build, and the old page should get no more polish. Sheet 408 replaces it: same frame as every other page, amounts that follow how many he cooks for, and the steps at last
- Purse, going into Debts: the chart is gone at once while the words are still leaving (8.0 s). They should leave together
- Investing says "Nothing here yet" and "Nothing on the chart yet" on a page with nothing else. Keep the first
- Large text, Log: the dial loses the word above "From Tess"

## Good

- Home: Settings and the grid mark stay clear of the edge with large text
- Tonight's page is full: the dish, then what goes in it with amounts
- Water: every tree stays where it stands, "23 days" is right, one Undo line, and it puts everything else back
- Log: "2 notes, 3 lists today", real times, six whole rows in Packing with ticks he can see, a note no longer repeats its own title
- Purse: Debts says "0", not "about 0"
- Large text: Log keeps "A note" at the foot
- Going back from the full recipe lands on Recipes

## Please film next time

Light look for Home, Water and Purse, and Journal's page after watering.

## Second look: e56c5ffe, with light (the `fix-` recordings)

Nothing new holds the phone build. All five fixes work: the launch ground matches in light and dark; Debts' words are gone before the month's come; Journal's "Today" says "done" with the count and Tuesday, and goes back with Undo; Home says "Weekend, 5:58 pm" whole with large text; Log's caption is clear of the wall.

**One thing to confirm, not a new fix**: the foot words also cross in Watch, from Today to Journal ("Water" over "Plant", `fix-light-water` 3.2 s) and going into Debts (`fix-light-purse` 8.4 s). The newer foot fix must cover every room and both directions, not only leaving Debts.

**Light, first look**: Home, Water and Purse read well. Room colors are dark enough on white, the picture edges melt into the page, and nothing is lost that dark shows.

Can wait:

- The Undo line has two colors of its own (blue line, red "Undo"). With plum and green on Journal's page that makes more than four. The line becomes ink 2, "Undo" the room's color, as on sheet 408. Same in dark
- Debts and Investing keep an empty chart slot that says "Nothing on the chart yet". On Debts the list below is full, so the slot looks broken. It waits for the centerpiece work; until then Debts drops the line
- Debts, both ways: the chart appears and vanishes in one frame while the words fade. They should go together
- Large text, Log: "Tap to open it" sits tight under "12 minutes ago". 4 pt more
- Launch: about 2 s of empty ground before Home's words, here in the simulator. Measure it on the phone before changing anything
