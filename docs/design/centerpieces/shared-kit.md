# How a room fills the shared parts (the widget, and sheets 415 and 417)

The code is in `Features/Landing/Kit` (`LandingWidget`, `HintStore`, `HintLine`) and `Features/Landing/Shell/ComingBack.swift`. The rules are Design's: `docs/design/tess-built-rooms/sheets.md`.

## The widget

Kaushik dropped the plain widget (sheet 414) on Dec 30, 2026, 8:40 PM PST. The widget stays as on his phone: a big line, a smaller one, an even smaller one and a small picture that changes with it. Each is one line, never wrapped.

| Field | What goes in it | Example |
|---|---|---|
| `header` | why it is here; the kit sets it in capitals | "Eat first" |
| `big` | the whole name | "Black bean tacos" |
| `bigShort` | a shorter true name on one line, never the first words cut off | "Tacos" |
| `big` with `bigIsNumber` | one number, with `unit` ("workouts") or `isAbout` | "315" |
| `middle`, `middleShort` | one line about it, and a shorter one for large text | "Open since Sunday" |
| `small`, `smallShort` | an even smaller line: what a tap does, or one more fact | "Tap for the recipe" |
| `face` | `.deck` in Training, `.galley` in Kitchen, else leave it out | |

- The landing's `.glyph` slot holds the shown item, so the picture follows the widget.
- Hand over the whole name, not in capitals and not cut. The big line is 262 pt wide, about 13 letters at full size. A longer name steps down to 0.7 of the size, then `bigShort` is used. Without one, the kit leaves out what follows "with", "for", "from", "in", "on", "at" or a comma. VoiceOver always says the whole name.

## The line under the centerpiece

In the landing's caption slot, replace `.lines([hint])` with:

```swift
.hint(RoomHint("Up and down for weight, across for the next lift", .deckWeight, .deckLift,
               fact: "Bench goes up 2.5 kg tonight"))
```

- Name every gesture the words teach. The hint stays until each was made three times, and comes back after 30 days without it.
- `fact` is one fact about the room that no other place on the page says. Without one the line is left empty once the hint is learned.
- The centerpieces count their own gestures, so there is nothing else to call. What the piece says under his finger still wins.
- Keep the slot's id the same whether the hint or the fact shows.

| Room | Gestures |
|---|---|
| Deck | `.deckWeight`, `.deckLift` |
| Galley | `.railSlide`, `.railPull` |
| Log | `.wallLean`, `.wallOpen` |
| Lookout | `.lookoutNight` |
| Purse | `.purseSpend`, `.purseRead` |
| Watch | `.meadowHold` |
| Home | done, in the mosaic's caption |

## Coming back after days away

In the room's driver:

```swift
func comingBack(model: AppModel) -> RoomBack? {
    RoomBack(id: "today", header: "Where you left it", big: "Just the bench",
             middle: "Three sets, about 10 minutes",
             step: ShellStep(id: "start", verb: "Start", object: "just this"))
}
```

- `id` is what your `handle(.openItem)` opens, `step.id` what your `handle(.action)` runs.
- 10 minutes at most. What can't wait goes first: a bill due within 2 days, an event today.
- Return nil for a room he wasn't using. The Lookout never has one.
- An absence is 3 days since he last opened the app or did something in it, whichever is later: `DaysAway.shared.days(engine:at:)`. Home and every room use that one.
- Never how many days, what was missed or what is behind.
- The shell does the rest: "Welcome back", "Nothing piled up while you were out", once per absence, and the whole room as soon as he does it, opens a door or leaves.
- It is read on every draw of that room, so answer from facts already loaded.

## On the simulator

`-hints new` or `-hints known` starts with no hint learned, or all of them. `-daysAway 5` plays a return.
