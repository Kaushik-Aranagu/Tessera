# How Tess knows the screen, and moves it

The engine side of `elements.md` is in `TesseraTess/Harness/Elements`. This is the app side: one mapper that every
room shares, so a room does not build a `TessFrame` itself.

- `TessScreenMap` (`App/Tess/TessScreenMap.swift`) reads the `Screen` the shell draws and makes the `TessFrame`. It
  also turns her calls back into the `ShellIntent` a tap sends, or a switcher turn.
- `TessScreen` is the link, on `AppModel.tessScreen`. The shell sets `read` and `play`, and calls `touched`.
- `AppModel.ask` uses it when the phone's own grammar has no answer. With `read` unset, Tess answers as before.
- `setLook` and `showLooks` are not offered: the shell can't draw a new look yet.

## The shell (once, in `RootShellHost`)

```swift
model.tessScreen.read = {
    guard !model.isWorkoutPresented else { return nil } // nil when anything covers the shell
    let route = navigator.route, state = navigator.state
    return TessScreenMap(screen: content().screen(for: route, state: state), route: route, state: state,
                         store: model.store, classes: model.classes,
                         hook: drivers[route.room]?.tessHook ?? TessRoomHook(), touch: model.tessScreen.touch)
}
model.tessScreen.play = { step in
    switch step {
    case let .intent(intent): handle(intent)
    case let .window(across, vertical):
        if let across { navigator.state.switcherIndex = across }
        if let vertical { navigator.state.switcherVerticalIndex = vertical }
    }
}
```

`ShellRoomDriver` gains `var tessHook: TessRoomHook { get }`, with a default of `TessRoomHook()`. Where a tap lands on
an item, call `model.tessScreen.touched(place, id)`.

## A room

A row whose id is an object's id, or holds one (`best:<id>#b`), needs nothing. A room adds a hook for two cases only:
a row with a plain id, and a keystone it draws itself. A screen with several scenes (Bridge) lists what each place shows in `scenes`; `keystone` fills only the keystone place.

```swift
// DeckRoomDriver
var tessHook: TessRoomHook {
    guard let model else { return TessRoomHook() }
    let routine = model.todaysRoutine()
    return TessRoomHook(
        shown: { id, _ in
            id == "today" ? routine.map { TessShown(id: id, object: $0.id, name: $0.title) } : nil
        },
        keystone: [] // the board's lifts, as TessShown(id: the id a tap sends, name: "Bench Press", kind: "lift")
    )
}
```

The object's class gives its `kind` ("task", "note", "routine"), which decides what "done" or "start" does. Private
things keep their label here, because her line can repeat the name on screen. Claude still gets the thing itself
through the ask's object handles.
