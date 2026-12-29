# The agent control center (spec, not built)

Step 2 of the plan Kaushik approved on Dec 29 ("Tess and her experts: the agent plan"): *see what each agent is doing,
and stop any of it*. Done when **every agent run appears there, and stopping one also stops its helpers**.

This is for Design to draw from. Nothing here gets built until he has tried talking to the Deck. The engine facts are
from reading the code at 81d66945. Nothing was run for this. All sample words below are made up.

## 1. What it answers

He opens it with one of five questions, in this order:

| His question | What answers it |
|---|---|
| Is anything working right now? | Who is working, on what, and for how long |
| Can I stop it? | Stop, on one agent or on all of it |
| What did it do? | What he asked, who took part, what changed, and Undo |
| What did it cost? | "About 2 cents", per run and for the month, by agent |
| What does this agent know, and what may it do? | Its notebook, past talks and allowed actions |

**Be honest about how much is live.** Today only one ask runs at a time, a new ask stops the old one, and most end in
seconds. So the live part will usually be empty, and the page must be worth opening for what already happened. The live
part starts to matter with night work (step 4) and helpers (step 6). Draw it so those fit without a new screen.

## 2. What he sees

Three levels, each a tap deeper. Design decides the form. House rules apply: no cards, pills, dots or stock lists, no
full stop at the end of a line, and no streaks.

**Level 1: everyone.** Tess, then her experts by room name (Deck, Galley, Log and so on). Each has its name and one
line: what it is doing now, or the last thing it did.
- Working: "Deck, reading your last six bench days, 4 seconds"
- Resting: "Galley, planned salmon bowls, yesterday"
- Never used: "Lookout, nothing yet"

One agent asking others must read as a family: Tess asked the Deck and the Galley, and they answer to her. That is the
one relationship the picture has to show. Two levels exist today; helpers will make it three. There are at most three
experts at once.

**Level 2: one agent.** Its recent work, newest first, then what it knows and what it may do.
- *Work*: his question, when, how it ended, what it changed
- *Knows*: its notebook pages, which he can read and delete, and its past talks (kept 90 days)
- *May do*: plain sentences from its real list. For the Deck: "Reads your training, logs sets, writes notes"

**Level 3: one run.** The question, who took part, the steps in plain words ("Read 6 workouts", "Logged bench press"),
what changed with one Undo, how long it took, and about what it cost.

**How a run can end**

| State | Words, for example |
|---|---|
| Working | "Reading your last six bench days" |
| Done | "Answered, logged 2 sets" |
| Part of it not done | "Logged 2 sets, but moon hop not done" |
| Stopped by him | "Stopped, nothing changed" |
| No answer | "No answer, Claude couldn't be reached" |
| Cut off | "Cut off when Tessera closed" |

**Getting there.** I suggest two ways: Settings, under Tess, and by asking her ("what are you working on"). While
something takes long, her "Asking Claude" line could open it too. It stays off Home.

## 3. Stop

- **Stop one agent**: it stops, and so does everything it started. If Tess asked two experts and he stops one, she
  answers with the other and says who is missing.
- **Stop everything**: one action, always in reach while anything works.
- **What a stop does to changes**: a stopped run's changes are taken back, and the line says "nothing changed". A run
  that had already answered keeps its changes, named, with an Undo. Nothing is ever half kept without a word. This
  part is built.
- **What a stop can't do**: get back money already spent. The run keeps its cost.

## 4. Which parts exist

| Part | Today | Missing |
|---|---|---|
| Who the agents are | `AgentSpec.shipped`: Tess and 8 experts, with room name, personality and allowed tools | Nothing calls `AgentRegistry.sync()` in the app, so there are no Agent objects in his store. Nothing calls `spawn` either, so a room he makes gets no expert yet |
| Runs | `TessRunStore` keeps the last 20 asks to Tess for a day, without words once they end | No agent, parent, end reason or cost. Experts' runs are kept nowhere |
| Steps | `RunTrace`: each Claude call and tool with time, cost, outcome and run id. The last 2,000, on the phone only | No agent name, and an expert's run doesn't say which ask it belongs to. No plain words for tools |
| Live state | `TessRunEvent` streams words, changes, refusals and who speaks | It reaches only the screen that asked. While Tess asks experts, their progress is thrown away |
| Stop | `TessRun.cancel()` stops the whole ask, experts included, and takes back what it had changed | Stopping one expert while the others go on |
| Undo | `ActionEngine.takeBack(all:)` and `ChangeLine`, new in 81d66945 | A change doesn't say which run made it |
| Cost | A Claude call ledger with the $100 monthly cap. The trace has a cost per call | The ledger can't say which agent spent it |
| Knows | `AgentNotebook` and `AgentEpisodes`. "What Tess knows" shows beliefs | No screen for notebooks or past talks |
| May do | `AgentSpec.tools`, checked in code before a tool runs | Plain sentences for each tool |
| Other Claude work | Home's lines, day plan wording, recipe links, made rooms. All are in the ledger | They aren't agent runs. Show them as "small jobs" under Tess, so no spending is missing |

Two faults found on the way, to fix with this piece:
1. **The experts' own limit of 8 rounds isn't used.** `rounds` checks the general limit of 10.
2. **Settings can't yet add up spending by agent**, because every call through the Door is filed under one name.

A third is fixed already: a stopped ask could leave an expert's changes drying for good, and Tess asked Claude once more
after the stop (`StoppedAskTests.swift`).

## 5. What to build

**A run record**, one per run, written when it starts and when it ends:

| Field | Example |
|---|---|
| Agent, and the run that started it | Deck, started by Tess's run |
| Asked by | him, an event, or the night |
| Started, ended, how it ended | 6:12 pm, 6:12 pm, done |
| Changes made, changes refused | 2, 1 |
| Calls, tokens, cost | 3 calls, about 2 cents |
| Its past talk | a link, never a copy of the words |

- The record holds **no words of his**. The question is read through the link to the talk, so deleting the talk removes
  the words here too. An expert keeps its talks 90 days, but Tess's own conversation is kept 7, so older asks to her
  show what was done without the question ("Logged 2 sets, words no longer kept").
- It joins `PrivateWords.mirrorClassKeys`, so it never enters a backup, the iCloud copy or an export. Kept 90 days, like
  the experts' talks.

**The rest, in order**
1. The run record, with agent and parent on every trace step and ledger row, and a run id on every change.
2. One live list of runs in the engine that any screen can watch, with Stop for one run and its children.
3. The two faults above.
4. **A room he makes gets its expert.** Making a room calls `AgentRegistry.spawn`, launch calls `sync()`, and rooms he
   made before get theirs once. A new expert starts with plain reading, notes and tasks, its room's own kinds and no
   helpers. Rooms about money, body or health keep their walls, and a private room's expert is only ever "Private
   room". Until then his rooms have no expert to show or talk to.
5. The screens, from Design's sheet.
6. Later, if he wants it: let an expert rest (Tess answers for it) or give it its own spending limit. All stay on by
   default.

No new Claude calls are needed. The page reads what the phone already has, so opening it is free and works offline.

**Tests that decide it is done**
- An ask that uses Tess and two experts leaves three records with the right parent, and their costs add up to the
  ledger's.
- Stopping Tess stops both experts, and no Claude call starts after the stop.
- Stopping one expert leaves the other running, and Tess's answer says who is missing.
- After any stop, nothing is left drying.
- Making a room adds exactly one expert to level 1, and removing the room lets it rest without losing its notebook.
- Closing the app in the middle shows "Cut off" on the next open, never "working".
- No record, trace step or backup holds his words, a health value, an amount or any part of the key.

## 6. For Design

**Please draw**: level 1 at rest, level 1 with Tess and two experts working, level 2 for the Deck, level 3 with a change
and its Undo, the moment of a stop, and the first day with nothing in it. Also a private room, which is only ever
"Private room", and long questions at the largest text size.

**Keep from sheet 407**: a room speaks through its own title word and color. The same word and color should mean that
agent here, so he knows the Deck at a glance.

**Choices that are Design's**: how the family is drawn, whether level 1 lives in Tess's layer or on a page of its own,
and how "working" moves without costing battery at rest.

**One to put to Kaushik on the board**: whether he sees the cost of every run, or only the month by agent. My
recommendation is the month on level 2 and each run's cost on level 3, so it is there when he looks and never in the
way.
