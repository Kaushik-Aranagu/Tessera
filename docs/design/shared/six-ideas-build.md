# Building the six ideas (sheets 426 to 431)

Kaushik, December 30, 11:32 PM: "They're all good." That is a yes to build all six. They go in the phone build **after** the one being tested now. `claude/version-three-next` takes only fixes, so work on your own branch from it. An install still needs his own message.

Touch them: https://claude.ai/artifact/GqCJtAVZJJvAYcPTmESkYi. The drawing's code is in `docs/design/boards/r66/index.html`, search for the sheet number or the names below. None of them needs a new stored field.

For all six: sentence case, no full stops, Undo 10 s, every hand movement also as an accessibility action and as something he can say. Reduce Motion: the change simply happens. Animate only through `MotionPolicy`.

## 426 Swipe a unit to turn it. Training first, then Kitchen, Weather
- The zone is the unit itself, 10 pt to its left, 64 pt to its right, 46 pt above and 16 pt below its baseline. Only a touch that starts there turns it; the bar's own drag keeps the rest
- A swipe of 20 pt either way, or a tap. The unit follows the finger up to 40 pt, then springs (stiffness 240, damping 20). The number rolls (150, 19)
- Every weight on the page turns together, 30 ms apart, top to bottom. The plates don't move: the bar is the same bar
- Whole pounds. The stored weight stays in kilograms and never changes by looking. The choice is the setting that exists today, "Weights are in"
- A time's unit: "6:30 pm" becomes "1:20 to go" and back. It goes back by itself when he leaves. Through `HouseTime`
- Where: `turnUnit`, `EXTRA.unit`

## 427 Every line leads somewhere. The shared kit, first in Kitchen
- Every small line carries what it came from. A tap opens that page. A line that came from nothing isn't shown
- The words fly: 620 ms, cubic-bezier(.3,.75,.2,1), the line's own words cross to the page's name between 30% and 70% of the way. Back sends the same words home
- At least 44 pt high to touch, even when the line is small
- Where: `flyWord`, `LEADS`

## 428 Hand it to Tess. Intelligence and the shared kit, first in Kitchen
- Hold a word 0.26 s without moving more than 9 pt. It lifts, one touch in the hand, and its place keeps a 20% copy. Her eyes follow it
- Within 96 pt of her she takes it: it shrinks into her in 260 ms, she swells to 1.16 and blinks. Anywhere else it goes home
- The wheel then holds three things to ask about that one thing; the last is always "Tell me", with two things he could say. Her words are in Newsreader. Back puts it away
- The first answers come only from what the app has, at once, with nothing sent. If a question has no true answer, it isn't on the wheel
- Holding a thing that can be marked done still marks it done: the difference is the movement. Carrying starts only after 9 pt of travel **after** the hold; staying still finishes
- Where: `EXTRA.tess`, `KASK.t_*`

## 429 How long do you have? Home
- On Home's one thing: up is more time, down is less. 26 pt a step: 5, 10, 15, 30, 45, 60 min. One light tick a step
- While the finger is down the time is the big word. 650 ms after it lifts, the thing itself is the big word
- Only things whose length he has shown at least three times. "About" on every total. Nothing fits: "Rest", "Nothing that short is waiting"
- Sideways goes back to what comes first. Holding still finishes. Forgotten when he leaves Home
- Where: `FREE`, `homeDraft`

## 430 Done things become stars. Centerpieces draws the sky, Home says what was done
- The light leaves its window 0.5 s after the strike and takes 1.7 s to its place, on a small curve, with a tail of six fading tiles. Then it glows between 78% and 100%, slowly
- One star for each finished thing, in its room's color, white in the middle. A tap within 8 tiles of it writes its name and time in the caption place
- Places are fixed from the thing's id, never on the moon, at least 6 tiles apart, 14 or more tiles from the top edge so it isn't lost in the fade
- By day it is faint, by night bright. Gone at 4 am. No number anywhere, and nothing about how many
- Money and health make no star. Undo brings the light back down in 600 ms
- Where: `STAR1`, `townOf`

## 431 Join two notes by hand. Notes
- Stand still on a word 0.42 s. It lifts off the wall. Move, and the word under the finger swells to say "here"
- Let go on another: they take the second one's color, both open the other, and the line says "Lamp repair and weekend, linked" with Undo. Let go anywhere else: nothing happens
- It is the ordinary link between two notes that exists today. The color is only how the wall draws a link
- Sliding to read stays as it is: any movement before 0.42 s is reading
- Where: `join`, `EXTRA.link`
