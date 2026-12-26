# Purse, Level 1 and Level 2: what still differs from the board

Checked on Dec 26 against Builder A's `ios/deck-levels` at 4b27a3c4 (the root shell, where the Purse is `PurseRoomContent` with `PurseRoomDriver`). This is for Builder B. The contract is sheet 284 (`docs/design/levels-284.md`), and what changed on the board this round is sheet 393. The index rules are in `docs/handoff/design-sheets/money-index-system-279.md`. The board is https://claude.ai/artifact/Tq1KkB6diZUzCjV6xp98Xp v115: open the Purse, turn the dial, tap a door, then tap Food.

## Where it stands

- The Purse sits in the root shell. The chart stays when a door opens, and Tess is there at every level. The six doors have the right names
- Level 1 is a plain `.list`. This month lists every spend by kind and day. Kinds lists its indices with "On the chart above". The other four say "Not set up yet"
- There is no level 2. In the root shell a row tap does nothing (`PurseRoomDriver.handle`: `case .openItem: break`)
- There are no amounts on any page

## The rule that changes: amounts show inside the Purse

1. The code says "never a figure on the page outside the widget's numbers". The board and sheet 284 show amounts at levels 1 and 2, always as "about". Build it that way
   - "about" is Figtree 12 pt in ink 2, just before the number. The number is whole: no cents, no sign
   - An index is a plain number, never "about" (Pace 74, Portfolio 102.4)
   - Never red or green. Kinds wear their own colors, and what's still to come is slate
   - Exact amounts with cents stay on a spend's own page
   - Amounts still never reach Home, widgets, the Lock Screen, logs or backups
   - A private kind reads "Private spend" with no amount and no place in a named kind. It still counts in the totals
2. **More than one currency.** Rows show the month's most used one, as the chart does. If there are others, the door's line ends with how many spends were left out ("October so far, 3 more in rupees"). Never add two currencies together

## The frame

3. **Kit.** Level 1 uses `RankedPage`, level 2 uses `ItemPage`. The kit-wide fixes in `deck-checklist.md` apply here too. `LevelRow` needs an `about` flag like the one `ItemFact` has
4. **Nav word.** "Doors" at level 1 and the door's name at level 2. Today it reads "Purse"
5. **Door title.** The name is ink, not the room color. Its line is 15 pt in ink 2. Drop "N spends, newest first" and "no figures here"
6. **The chart follows the door.** Across on the Door title turns the chart to that category, and swiping the chart sideways turns the door. They share one place, as the dial and chart do on the landing. This is the chart's own turn, not a page change
   - At level 2, the chart shows the opened row's index if it has one (Food opens FOOD)
   - The prototype's chart can't do this, so the board always shows This month. The app is right to differ here
7. **Captions**, at both levels:

   | Door | Caption |
   |---|---|
   | This month | "Across for a category, up and down for an index" |
   | Kinds | "Each index line is one kind" |
   | Saving | "Savings rise as their own index" |
   | Investing | "The index line is the portfolio" |
   | Debts | "Debts fall as their own index" |
   | Mine | "Make one with Tess" |

   While a category has no index, its caption is "Nothing on the chart yet"
8. **Foot, level 1.** The Purse says "Log", not "Add". Then "Ask" with "Tess about {door}"
   - This month, Kinds: "a spend"
   - Saving: "a move to saving"
   - Investing: "what you added"
   - Debts: "a payment"
   - Mine: "Make" with "an index with Tess". The verb changes here, so the old word leaves left and the new one comes in from the right, as in point 3 of the Deck's list
   - Until a door can really log its thing, show only Ask there
   - Logging still uses a system alert with a text field. Type it in the app's own line at the foot instead, the one Ask uses (`BottomChrome`)

## The doors (level 1)

9. **This month.** Line: "About 2,125 still yours"

   | Title | Sub | Value | From |
   |---|---|---|---|
   | Still yours | "Until the 31st" | about 2,125 | MONTH's last solid point |
   | Closes at | "If it keeps this pace" | about 179 | MONTH's last forecast point |
   | Pace | "Calmer than September" | 74 | SPEND: this month so far ÷ last month to the same day × 100 |
   | Next drop | "Phone, on Monday" | about 45, slate title | the next bill |
   | Rent | "On Friday" | about 1,450, slate title | the bill after it |

   - Still yours and Closes at need money in. With none logged, leave both out, start with Pace, and make the line "About 412 spent so far"
   - Pace words: below 95 "Calmer than {month}", 95 to 105 "Close to {month}", above "Faster than {month}". Leave it out when last month is empty
   - The two bill rows wait for bills. Never guess one
   - Closes at uses a straight pace today. Once bills exist, take them out on their dates and pace only everyday spending (279)
   - The list of every spend moves to level 2, under each kind
10. **Kinds.** Line: "October so far". One row per kind, most spends first, as the app sorts them now
    - Food: "12 spends, mostly groceries", about 412, ochre. The sub is the count and the most common note, or just the count
    - Title colors are the kind colors in the landing contract (Home clay, food ochre, going out slate). Any other kind is ink
    - More than seven: the last row is "N more". Private spends are one row, "Private spend", last, with no amount
11. **Saving.** Line: "On plan", only once a plan exists. Before that it's the total: "About 5,400 put away"
    - Japan: "Two thirds there, for spring", about 3,400, gold. Rainy day: "Three months of basics", about 2,000. Next move: "In 6 days", "Oct 31"
    - Today the app can answer the balances: pools of kind `saving`, with their moves and money in. Goals and dates need Core
12. **Investing.** Line: "Quiet this week". Portfolio: "Above cost since Oct 3", 102.4. Monthly add: "On the 1st", about 300. Nothing reads this yet
13. **Debts.** Line: "Ahead of schedule". Car loan: "Paid off by May 2028", about 6,200. Card: "Paid in full each month", 0. Nothing reads this yet
14. **Mine.** Line: "2 you made". India: "A month, family and the loan", about 680. Badminton: "A month, courts and shuttles", about 42
    - Titles are sentence case. Capitals belong to the chart's tickers only
15. **An empty door** says one true line and offers one thing: "Nothing here yet", with the foot. Not "Investing comes with its own accounts"

## The Food page (level 2)

16. **Title.** "Food" over "October so far". Across goes to the next kind
17. **Facts:** about 412 spent (in the room color), about 550 usual, 6 days left. Usual is the average of the last three full months. With fewer, show "—"
18. **Body: the `ledger` kind**, new next to `SetsBody` in the kit
    - The newest five spends, each 44 pt: the date at 14 pt in ink 2 (78 pt wide), what it was at 17 pt in ink 2, and the amount on the right in Outfit Light 20 in ink
    - What it was is the spend's note, else its kind. A private note reads "Private spend", with no amount
    - One line under them, 15/22 in ink 2: "The newest 5 of 12 this month". Leave it out when all of them fit
    - Tapping a spend opens its own page
19. **Foot:** "Log" with "a food spend" (the kind is already filled in), then "Look" with "at September". Look rolls the numbers and rows to last month in place, and its object becomes "at October"
20. **Other rows** open the siblings body until their own page is drawn, with "Open" and "Ask" at the foot. The amounts there say "about" too

## Needs from Core

In the order that fills the most empty space:

1. **Bills:** name, amount, day of the month, and paid or not. They answer Next drop, Rent, the chart's bills floor and an honest Closes at
2. **Saving goals:** a target and a date on a saving pool. They answer "Two thirds there" and "On plan"
3. **Debts:** the balance, the monthly payment and the end date
4. **Index:** a saved rule over the ledger (279). It answers Mine
5. **Holdings** for Investing. Last, since it needs a price source
6. **Sample data:** money in, two bills, two saving pools and three months of spends, so the Purse isn't half empty while sample data stays on
