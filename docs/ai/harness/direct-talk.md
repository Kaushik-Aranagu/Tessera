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
- One line says everything it changed, from what really ran and not from its words (`ChangeLine`): "Deck, logged bench
  press 1×8 at 80 kg, back squat 1×5 at 100 kg and noted, but moon hop not done". Over 120 characters it names the
  first ones and counts the rest; what wasn't done always gets its words. A call that worked when made again isn't said
  to have failed, and what it keeps for itself (`remember`, its notebook) isn't said when it fails. One Undo takes back
  all of it, and says so if something couldn't be.
- Several at once: what he says while an earlier ask is going waits in `AskLine` (one on `TessRun`), in order, and starts
  once the one before has landed and been up for 2.5 s. What the phone does by itself never waits. Who it is for and the
  screen it means are taken when he says it. The same words within 10 s are done once.
  - Stop ends the one being done, takes its changes back, and holds the rest: "Go on" for 10 s.
  - "No, make it eggs" or "no, seven" stands in for the one just before; "never mind the gym" takes out the one it
    names. Only clear words count (`AskWords`): anything else waits, and Tess, who sees both, puts it right.
  - A question of hers holds the line up to 20 s, so what he says next answers her.
  - If Claude can't be reached the rest isn't tried: "Again, both, with the same words".
  - What waits is kept in `tess-waiting.json` (this phone only, no key or secret word, never in a backup). After a
    restart it is offered, never run, and it is gone the next day. A file that can't be read (a locked phone) is
    left alone and read before the next save. Tests: `AskLineTests.swift`.
  - On screen (`AskMove.swift`): his words go from where he said them to where they wait in 300 ms. In a room their turn
    takes them back up to the title's place; in Tess's layer "Next," goes and the line stays. With Reduce Motion they are
    simply there. After a restart "Go on" is at Home's foot until he touches it, asks something or opens a room;
    the touch opens Tess's layer, where the answer comes. A change just made says so beside Tess with its Undo for
    10 s, on Home as in the rooms, and both stand together. What he changed in her layer says so once it has closed.
- Stopping an ask, or starting another past the line, takes back everything it had changed, also what an expert was
  still writing for Tess, with the expert's memory of it. Nothing is written and Claude isn't asked again after the
  stop. An ask that another one stopped is always named: "Didn't finish “add milk”, say it again if you still want
  it". After a stop the line is "Cancelled, nothing was changed" for Tess and "Stopped, nothing changed" in a room. A page an
  expert wrote in its own notebook stays. Tests: `StoppedAskTests.swift`.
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

## 4. What the app does

Written from sheet 407 (`docs/design/tess-built-rooms/sheets.md`, PR #1503). Not yet compiled or run on the Mac.

- `AppModel.ask` reads `live.address` first. The phone's grammar gets the words without the address; for Tess it gets
  the whole phrase. If the grammar understood nothing and a room was named, `landRoom` asks that room.
- `RoomTalk` (`Features/Tess/RoomTalk.swift`) holds what the screen shows: who speaks, the words, the times (0.5 s, 4 s,
  gives up at 12 s; words stay 9 s; the room keeps the talk for 5 minutes).
- In the room itself its title word is the voice (`RoomVoice`) and the words show in the masthead (`RoomMasthead`).
  Holding Tess there listens for the room. Anywhere else the answer shows in Tess's layer (`RoomAnswer`), and the room's
  name rests beside Tess afterwards (`RoomFollowWord`); a touch goes back to Tess.
- The engine stores the turns of a talk with a room. `TessLayerModel` stores only lines to and from Tess.
- `-talkWalk ask|talk|hand|change|slow|off|nokey|home|homehand` plays each scene on the simulator with made-up words. Nothing
  is sent and no key is read.

Not done: a value the Deck changes is not drawn in the Deck's color while it dries. Tess's own lines stay upright.

## 5. Not proven

- Nothing here has run against Claude. The tests use scripted answers.
- Whether the Deck answers better than Tess alone. Ask both the same training questions and compare before a second
  room is added.
- A sentence can still go to the wrong one. Count how often `hand_to_tess` is used and how often he says "back to Tess".
