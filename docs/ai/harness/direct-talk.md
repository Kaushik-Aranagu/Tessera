# Talking to a room's expert directly

Kaushik, Dec 29: "task or room or domain specific experts and manager and coordinators that can be talked to". The plan
is "Tess and her experts: the agent plan"; he said "the plans sounds good. go ahead" the same day. This is its first
piece: the Deck answers as itself and remembers. It replaces the October reading in `agents.md` that only Tess talks
to him. Tess can still ask the rooms (`ask_agent`), unchanged.

Code: `Harness/Agents/RoomAddress.swift`, `Harness/Agents/TessRun+Direct.swift`, small hooks in `TessRun`,
`TessConversation` and `TessLive`. Tests: `DirectTalkTests.swift`.

## 1. Who a sentence is said to

`TessLive.address(sentence, frame:)` runs on the phone, with no model, before the capture grammar. In order:

1. **By name.** "Ask the Deck how bench went", "Deck, what's next", "hey Deck", "talk to the Deck", "back to Tess".
   "Add deck screws to the list" and "go to the deck" are not addresses.
2. **A follow-up.** The expert just talked to keeps the turn for 5 minutes, while he is still where that talk began.
3. **The room on screen.** In the Deck's room, a question needs no name.
4. **Tess**, for everything else. A command about something on screen, a look change and a question about how the app
   works stay with her even in the Deck's room.

`TessRun.directAgents` lists who can be talked to. Only Training (the Deck) for now; the code holds for every room.

## 2. How the expert answers

- As itself: its personality, a role for talking to him directly, its expertise pack (Training's was written in October
  and never sent until now), its notebook, its beliefs and its last episodes.
- With its own tools and memory scope. Changes land as pending rows with Undo, like hers.
- Its words stream straight to him. Tess does not repeat them, so it is one call, not three.
- In its own room each message asks for an answer under 100 characters, because its words show in the title's place
  (sheet 407). It is a request to Claude, not a limit: the screen must still handle a longer one.
- Something outside its room goes to Tess through `hand_to_tess`, in the same answer and with no extra call.

A **sitting** is one unbroken talk. Its messages stay in memory exactly as sent and only ever grow, because the newest
Claude models refuse edited history. It ends after 30 quiet minutes, 40 messages, a policy change or Clear. The next one
starts from the store.

## 3. What is remembered, and where

| What | Where | Kept |
|---|---|---|
| The talk going on now | Memory only | The sitting |
| Each exchange | The expert's episode (600 characters a side) | 90 days |
| What the expert wants to keep | Its notebook | Until it deletes it |
| Who said each line | `Tess Turn`, role `expert:Training` | 7 days |

No class or field was added. A build that doesn't know the mark reads such a turn as Tess's.

**Tess is told.** Her pack carries the last three direct exchanges from the past day. They are never in her own history,
so she doesn't take the Deck's words for hers.

**The Deck is told too.** After a recent exchange with Tess, its next message carries that exchange in the words he used, by
the same rule as her own history: under lab everything but a key goes, under strict a masked turn stays on the phone.

**A wall that was in the way.** Episodes and notebooks refused weights, body facts and private words, so the Deck could
not keep "you weighed 82.4 kg" or a sore shoulder. Under lab, while `ClaudeSees.everything` is on (his Oct 27 ruling),
they now refuse only a key or a password with its value. Both classes stay out of every backup, copy and export.
Strict is unchanged.

## 4. What the app does (not built)

`AppModel.ask` needs one change, after the current phone build. It is Core's and the builders' file.

1. `let to = live.address(phrase, frame: map?.frame)` first, then give the phone's grammar `to.text`. For Tess, keep
   giving it the whole phrase.
2. If the grammar understood nothing, call `live.ask(to, frame:)` in place of `live.capture`.
3. Show the line as said by `answer.speaker`. The stream says it first (`TessRunEvent.speaking`), so the look can
   change before the first word. It is sent again, naming Tess, when the expert passes a question on.
4. When a stored conversation is shown again, `TessConversation.speaker(of:)` names who said each turn.

5. When Claude can't be reached, `answer.speaker.stillWorks` is the room's own phrase ("The board still works"). Nil
   means say nothing more.

How it looks: sheet 407 in `docs/design/tess-built-rooms/sheets.md` (PR #1503).

`TessLayerModel` also stores each line it shows. For an expert's line it must not store it as Tess's.

## 5. Not proven

- Nothing here has run against Claude. The tests use scripted answers.
- Whether the Deck answers better than Tess alone. Ask both the same training questions and compare before a second
  room is added.
- A sentence can still go to the wrong one. Count how often `hand_to_tess` is used and how often he says "back to Tess".
