# The screen side: his rules, and what an element asks for (Dec 30, research only, not agreed)

For Kaushik, the same thing in plain words: https://claude.ai/artifact/8AS9wnmMMQtCNa5sgcVnS9
Times are Pacific. "D" is the design thread, "C" the project chat. "Test" in a quote is Tess. Code checked: claude/project-thread-04ygnj.

## 1. His rules that shape data

| Rule | His words | When, where | Today |
|---|---|---|---|
| Places stay, content changes | "The UI bubbles or layout elements themselves stay on the page. It's the content that inside it that is changing... the contract or the communication between them should be taken care of or we should define it" | Oct 25 4:21 PM, D; docs/design/shell-contract-283.md | Follows: ShellContract.swift (Place, SlotPayload, Screen). The live workout is outside it |
| Drawing apart from what is drawn | "The UI frame itself needs to be isolated from what it renders" / "the app itself is a renderer... the basic renderer and, like, the control layer and, you know, data layer" | Oct 27 12:23 and 12:40 PM, D; note voice-built-ui.md | Partly: a centerpiece arrives as a key only (`SlotPayload.scene`), its facts come from the room's driver |
| Every element inherits | "first class rules for the element itself... it can be inherited by other elements... maybe all other layers too" | Oct 26 12:55 PM, D; sheet 288 | Partly: ElementRegistry has the dial, the Chart room's parts, the ranked page and nine item pages. No widget, switcher, summary or centerpiece |
| Fixed slots | "fixed layouts have validated to take only text that fits... it has to summarize it to a fewer words" | Oct 23 4:09 PM, D; sheet 224 | Follows; my sheet 414 breaks it (two-line names) |
| Data plane and control plane of a number | "when unit is changed the number automatically changes" (typos fixed) | Oct 20 5:14 PM, D; sheet 115 | Breaks: MeasureView is used only on the old Training page |
| Shown things link to their source | "whatever we say or show comes from somewhere, comes from something... at least there has to be that link" | Oct 23 11:56 AM, D | Breaks: `SlotPayload.lines([String])` and `DialDoor.lines` are bare text |
| Tess decides | "the implementation we should do as if test is taking all these decisions about how things are looking, what is changing" | Oct 23 2:22 PM, D | Partly: TessScreenMap reads the same Screen. Nothing lets her choose what goes on it |
| The screen is a scarce resource | "what is most meaningful to the current context to the user" / "All the data is at the ground layer, and... there are a lot of layers we are building on top of them, like views" (shortened) | Oct 15 12:18 PM, C | Follows |
| Shown data is its own layer | the 8:13 PM message | Dec 30, your thread | Partly: each room words its own |

## 2. Your proposal holds, with one more step

object > **shown thing** > **the screen** > element > touch goes back as one request

The step to add is the screen. A shown thing can't know what the title already said, so somebody has to deal facts out to the places. Home's "Candidate" and "Day" are the same two steps; every room needs them, so please make them shared.

**What the element says about itself:** the place, how many things it draws, the width and sizes it has. Never which object.

**What it gets, one shown thing:**

| Field | Notes |
|---|---|
| `id` | stable, also for things that are only worked out (Home's break 1), else motion and Undo fail |
| `name` | whole, shorter, shortest. The element picks the longest that fits. It never cuts or wraps |
| `line` | the same three lengths. Empty is allowed |
| `amount` | value, unit, the units it can turn into, `about`. A value, not text: digits roll and the unit can be swiped |
| `meaning` | next, done, best, low, expected, resting. Never a color |
| `sure` | known, about, probably. Never a number |
| `when` | a moment, an end, and "words change at". So nobody checks each minute (Home's break 2) |
| `from` | what it was made from, for the tap that looks down |
| `opens`, `can` | one place to go; actions as names, each with Undo or "asks first" |
| `where` | anywhere, this room only, this phone only. Health, money and private things are decided here, once |
| `because` | he did it, Tess did, time passed, news came. It picks the motion |

**Never crosses:** scores, rule names, how it was matched, what he didn't do, that something private was left out.

**What goes back:** `id` plus an action name. An element never writes.

## 3. Where it breaks for real elements

- **Wheel.** Can't ask per step while it spins. Give all doors and summaries at once (eight at most today). Which door is in front is the wheel's own state, not data.
- **Widget.** Its line depends on what the page already says, hence the screen step.
- **Centerpiece.** Amounts, not words, and two ways. It needs typed values and every step ahead of time (DeckBarLift.loads already does this), and answers once at rest. So a shown thing needs a second kind: a small fixed set of values per centerpiece, with the same `id`, `from`, `where`.
- **List.** A window of rows, a total, and the full detail only for the open row. Finding is a request, not a filter in the element.
- **Live workout.** Lasts an hour, outlives the app, shows on the lock screen. It needs its own object with a state. A timer is an end time; the element counts.
- **Undo line.** It shows something that happened and lives 10 s. It needs `until`, and undoes the whole chain.
- **Empty.** Three different answers: nothing to say, not known yet, too old to trust. Silence is a real result.
- **Several changes at once.** Let reactions settle, then the screen reads once, else a line moves three times.

## 4. For the object side

1. One rule for "words change at", used by every class with an age.
2. Abilities seem to matter more than parents on screen too: has an amount, can be ticked off, has a time, can go stale each map to one behavior of an element.
3. Try it on Training's one week first: name, line and amount for tonight, bench and the next workout. I draw it on his approved landing after that.
