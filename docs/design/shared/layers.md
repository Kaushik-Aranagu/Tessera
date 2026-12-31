# The six layers and the skeleton (sheet 446, December 31, 12:45 AM)

A drawing, not agreed. Kaushik is choosing between three layouts: number 27 on https://claude.ai/artifact/AsWW1CKFjy2TMC8gyX9Xzg. This page holds for all three. Nothing on a landing is built before his pick.

His ask, December 31, 12:23 AM: "we should break it down into various layers ... we'll have all the elements in that layer aligned properly, and when all of them come together, which one takes priority, and how different layers interact with each other, and how where Tess will rely ... an infrastructure layer, with the skeleton layer holding together, we can make Tess interact with those parts, and then when it has to interact something specifically within the data inside on the page, then we can improvise it better."

## 1. The skeleton: four values and one line

The skeleton draws nothing. It holds four values, and every layer works out its own place from them. No layer asks another layer where it is.

| Value | What it says | Who changes it |
|---|---|---|
| `at` | which thing is in front, with fractions while it moves (1.4 = on the way from 1 to 2) | his finger, Tess, news from the data |
| `open` | how deep he is: 0 the front page, 1 the thing's own page, fractions between | his finger, Tess |
| `line` | how high the line stands. Follows from the layout and `open` | nobody directly |
| `give` | the line's shape right now. Anything that lands, rolls or lifts pushes it at an x | every layer may push, every layer reads |

`give` is how layers feel each other. Tess lands at x 150: the line sinks there, the letters standing at 150 go down with it, and so does the plate beside them. Nobody wrote "when Tess lands, move the letters".

In the board: `stringOf()`, `pos`, `op`, `H` in `nlOn`. A push fades by itself in under a second. At rest nothing moves and the clock stops.

## 2. The layers, back to front

| Layer | Holds | Stands where | Listens to touch | Never |
|---|---|---|---|---|
| **Light** | the room's color, the hour, how full a live mode is | brightest at the line, fades up and down | no | words, edges, shapes |
| **Line** | one line, side to side. Horizon, bar, rail, ground, by the room | `line`, x 0 to 402 | pull it up or down to go in or out | a second line on the same page |
| **Thing** | one picture that tells something the words don't | on the line, on the word, or as the line itself | drags that start on it | the page's own words, numbers already written |
| **Words** | the big word or number, two small lines, the rows | the big one on the line, small ones under it | slide a big or small word to turn it, tap to open | two big things in one color |
| **Hand** | the room's name, the way out, what he can do now, what else there is, Undo | top and bottom edges, always the same place | taps and holds | facts |
| **Tess** | Tess, and what she says | rests on the line at the right | pick her up, tap her, talk | covering a word he is reading |

## 3. Places

All positions are for a 402 wide phone. Left edge 24, right edge 24, so 354 wide.

| Place | Layer | Where | One of |
|---|---|---|---|
| `name` | hand | x 24, y 52, size 28 | the room |
| `out` | hand | right edge, y 47, 44 tall | where back goes |
| `say` | hand, or Tess | x 24, y 90, one line | Undo, Tess, a fact, a hint |
| `big` | words | on the line, x 24, as wide as it can be | the thing in front |
| `under` | words | line + 24 and line + 56, sizes 24 and 17 | two small lines about it |
| `picture` | thing | on the line, or on `big` | what it looks like |
| `rows` | words | from line + 34, 74 apart, the one in front 34, the others 25 and softer | what is inside it |
| `act` | hand | x 24, 38 from the bottom, 40 over 17 | one word and what it will do |
| `next` | hand | right edge, y 790, a small wheel | the other things here |
| `home` | Tess | x 352, on the line | Tess |

How high the line stands:

| Layout | Front page | Opened page | What the line does |
|---|---|---|---|
| Walk | 562 | 226 | he goes along it, the next thing stands 400 further on |
| Wheel | 446 | 226 | everything turns around it, and what stops on it is big |
| Page | 424 with the bar, 590 with another picture, 628 for all notes | 178 when a number shares its middle with the bar, else 226 | it runs through the picture, and the picture is the page |

Opened pages are the same in all three: the line has gone up, the big word is small and stands on it, its picture is at the right, the rows hang below. So a thing looks the same however he came to it.

## 4. Which one goes first

When two want the same place, the first in this list keeps it and the other moves:

1. What his finger is on
2. The word or number he is reading
3. What just changed, and its Undo
4. The picture
5. Tess
6. The next things, waiting
7. The light

What that means in practice:

- **A picture never sits behind a word of its own color.** It stands on top of the word (plates on the letters of "Bests"), beside it, or fades out before it reaches it (the hills over "This week")
- **Tess finds an opening.** On top of a letter, in the hole of the 8, on a plate, or on the line. If a word needs her spot, she walks on
- **`say` holds one line.** Undo first, then Tess, then a new fact, then a hint
- **One layer moves by itself at a time.** Going in: the line rises and carries what stands on it, then the rows come, then the light settles. 0.6 s in all. What the finger moves is not counted
- **News waits** while a finger is down or a layer is moving, then the page changes once

## 5. How a touch finds its layer

From the front: Tess, then the hand's edges, then the picture, then words, then the line. The first one that wants the movement takes it, and the others follow the four values.

| He does | It means, everywhere |
|---|---|
| slides a word or a number | play or change it: right is later or more, left earlier or less. On the big number, up and down |
| taps a word on a front page | go in |
| taps the name or a number on an opened page | its workings (his pick, December 30, 9:34 PM) |
| holds | start it or finish it |
| pulls the line | go in or come out |
| picks up Tess | move her, or hand her a word |

**A title that plays, and the tap that shows the workings:** the tap stays for the workings, because he picked it. Play is always a slide. "Call the landlord" turns to "Text the landlord" when he slides "Call".

## 6. Tess: two kinds of reach

**On the skeleton**, in every room, with no knowledge of what's on the page:

| She can | It changes |
|---|---|
| go to a thing, or go along | `at` |
| go in, come out | `open` |
| point: stand on a place and look at it | nothing |
| bring a thing forward, or put it away for today | which thing is in front, with Undo |
| land, lean, jump | `give` |

**On a thing**, only what that thing says it can do: tick, change the amount, move the time, start. Its room carries that out, with Undo. She never writes by herself.

Between them stands one list, kept by the skeleton: **which thing is in which place, and where that place is now**. "Make it 87.5" goes: find the thing in front, go stand on its number, ask it to change, the digits turn, the plates follow, Undo in `say`. "What's after bench?" is only the skeleton. So she can do the first kind in a room that was finished yesterday.

She has weight, so she falls, lands and sinks the line, and walks home after 6 s. In the Purse she stays home, no play on money. Reduce Motion: she is simply there.

## 7. What comes from the data

The data side ends at the *shown thing* (its id, names and lines in three lengths, amounts, times, meaning, what it can do, what it's made from, where it may be shown). It never names a place. In between, one step deals each fact to one place, once: `big`, `under`, `picture`, `rows`, `act`, `next`, `say`. Written up in `/mnt/project-files/data-layers/classes/screen-rules.md`, part 2.

The skeleton gives back an id and an action's name. It never writes.

## 8. What a picture must bring

1. A **resting line**: how high above its own bottom the line runs through it, and from which x to which. For the bar that is the bar, for the town the shore, for the plates the ground
2. A **big and a small** size. Walk: 402 x 430 above the line. Wheel: about 210 x 190, to the right. Page: 402 x 520. Opened, in all: 200 x 96 at the right, standing on the line
3. **Places to stand**: where Tess can land, and where a word can fly to
4. It reads `give` at its own x, so it moves with the rest
5. Drags that start on it are its own. Everything else goes to the skeleton

## 9. Without moving, and without seeing

Reduce Motion: the four values jump, `give` stays flat. VoiceOver reads words, picture, hand, Tess. The big word can be adjusted (`at`), opened and acted on. Largest text: `big` stays as wide as the page, `under` and `rows` grow, and `next` leaves first.
