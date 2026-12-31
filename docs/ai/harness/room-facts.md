# Room facts

What is true in every room right now, in a few lines worked out by the phone, sent with each ask. Without them Tess had
to look up everything, and one thing she couldn't look up at all: the forecast.

Code: `TesseraTess/Harness/RoomFacts/`. Tests: `RoomFactsTests.swift`.

## Why it is built this way

- **Code counts, the model explains.** In Google's PHIA study, an agent that ran code got 84% of number questions about
  personal health data exactly right. The same model reasoning over the numbers itself got 22%
  (https://arxiv.org/html/2406.06464v4).
- **Kept ready beats searched for.** In LifeTrail (154 people, up to 91 days), memory organized ahead of time beat
  searching at question time by 4 to 18 points (https://arxiv.org/abs/2612.09085).
- **One source.** Each line calls the function the room's own page uses, so Tess and the page say the same thing.

## Who gets what

| Reader | Lines |
|---|---|
| Tess | The room on screen whole (8 lines at most), the first 2 of every other room |
| A room's expert, asked by Tess | Its own room |
| A room's expert he talks to | Its own room, sent again only when something in it changed |
| The phone's own model | The room on screen only |

## Rules for a line

1. Compute it in the room's engine file, never here. `RoomFacts+Rooms.swift` holds only the words.
2. The most useful line first. For a room he isn't in, Tess reads two.
3. Say what isn't known ("no income logged, so what is left isn't known"), so nobody guesses.
4. Money, body, the forecast (it hints at where he is) and private things are `.deviceOnly`. They go to Claude under
   lab, which ships On (his Oct 27 rule), and never under strict.
5. No streaks and no misses. Something to try is an idea, never a rule, and food is never called safe.

These lines are for Tess. They are not text for a screen, a widget or a notice.

## Adding one

Give the function's name and an example line to the intelligence thread, or add it to your room's function in
`RoomFacts+Rooms.swift` with a test. `TessRun.sendsRoomFacts` turns all of it off, for comparing answers with and
without.

## Not measured yet

Whether answers get better, and by how much, needs a paid comparison on made-up data. That hasn't been run.
