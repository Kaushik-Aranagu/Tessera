# Check of the Deck talking (bc967e30, a91547cf), Dec 29

Sixteen recordings against sheet 407 and the Undo ruling. All in black. Known and left out: "Deck" growing at the largest text size, long answers cut there, the first spoken word over a door's title, and the Undo line's colors.

## Fix before the phone build

1. **Tess jumps across the foot when a long line arrives.** For 0.2 s she stands in the middle of the screen, then slides back (`long` 6.8 to 7.0 s, `hand` 7.0 to 7.2 s, `undo-touch-long` 12.0 to 12.2 s). She never moves for words: her place is fixed and the words are laid out from it
2. **Long words print over the rows and the action word** as they come (same moments), and again when he touches them away (`undo-touch-long` 12.4 s). In: the rows and the word leave first, then the words come. Out: the words are gone before anything returns. When they leave on their own this already works (`hand` 11.0 to 11.8 s)
3. **Tess's answer looks like the Deck's.** After "That one is Tess's", her answer is Figtree in blue, the Deck's own look (`hand`, 7 s). It is `TessFont` in ink. That difference is the only thing that says who is talking
4. **"Add" on Bests opens the old Stats page.** Until sheet 405 is built, Bests has no "Add". Its foot is "Log", "a workout" (what "Add" does on Today), then "Ask". A set he logs is how a best is made. Library's and Plan's "Add" open old pages where he can really add, so they stay for now

## Can wait

- "Start" is still pale at rest (`LandingActionWord`, 0.35). Full color at rest, as in `build-check-4`. First in line for the next build
- "No key yet" shows through Tess's words as they leave. It waits until they are gone
- The flying question starts on top of the line it leaves and over "That one is Tess's" for a frame. It fades in over its first 60 ms, once clear of the line
- An answer of three lines: while his line rolls out, the last words print over each other for a moment (`ask-black`, 7.9 s). The lines step up first, then the word comes
- Coffee: "Cups, and kind" and "2 cups today, both flat white" fade through each other, and so do 0 and 2 (16.9 s). The old one leaves, then the new one comes. Its Undo sits over "Say", not beside Tess as the ruling has it

## Good

The word "Deck" listens and thinks clearly and nothing beside it moves. Who comes before what is said. His line stays through the handing over. "Stop", "still reading", "Stopped", "Again" read right. Leaving mid-answer is clean. "Add" works while Undo shows. Reduce Motion is still and complete.

## Long words at the largest text sizes

- Size stops at 28/34 pt, for Tess's long words, the Deck's receipt and "Undo"
- They use the full width, 354 pt, and end 12 pt above Tess instead of standing beside her. "Undo" is on her line, at her left
- They may take everything from y 412 down. The masthead, the picture and the caption stay; the rows leave
- Never "…". What doesn't fit is reached by dragging the words, whole lines at a time, and the last line shown is always whole. The 9 seconds start when he stops dragging
- A one-line Undo at these sizes sits above the action word, as built (`above`). At 28 pt "Deck, bench 82.5 kg" is one line

## Mosaic moods and Apps list

Both are the final Home. The doors on Home **are** the Apps list, and the moods are its approved mosaic (sheets 200 and 205, contract section 2). No other Home replaces them.

From the code, they already ship on: on the phone an approved feature is on unless he turned it off (`FeatureFlagStore`). Only `-demo` launches read the old "Off" in `ReviewChoices`, so these recordings show a Home with no doors that he never sees. Change the two `defaultValue`s to "On", so recordings show the real Home, and film `home` and `homehand` again. Not run by me, so check it on the build once.
