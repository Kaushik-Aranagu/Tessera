# How a room fills the shared parts (sheets 414, 415 and 417)

The code is in `Features/Landing/Kit` (`LandingWidget`, `WidgetName`, `HintStore`, `HintLine`) and `Features/Landing/Shell/ComingBack.swift`. The rules are Design's: `docs/design/tess-built-rooms/sheets.md`.

## The widget

`WidgetItem(id:header:big:middle:)`. Something he would be glad to know and wouldn't have looked for, never tonight's main thing again.

| Field | What goes in it | Example |
|---|---|---|
| `header` | why it is here, in sentence case | "Eat first" |
| `big` | the whole name | "Roasted red peppers" |
| `bigShort` | a shorter true name, for a name that fits no size | "Peppers" |
| `big` with `bigIsNumber` | one number, with `unit` ("workouts") or `isAbout` | "315" |
| `middle` | one line about it | "Open since Sunday" |
| `middleShort` | the same, shorter, for large text | "Since Sunday" |

- Hand over the name as it is. No `uppercased()`, no `NotesLandingPage.short`, no `WatchWords.bigFit`: the widget sets it on one line or two, in 36 down to 28 pt, and never cuts it.
- `small`, `smallShort`, `face` and the glyph are no longer drawn. If `small` said something that matters, it is the `middle` line or it goes. Please stop filling them, so they can be removed.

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
