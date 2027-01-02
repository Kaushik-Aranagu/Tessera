# Building what he said yes to on December 31 (sheets 433, 435, 437, 443)

Kaushik, 12:23 AM, on numbers 19, 21, 23 and 25: the icon "should work if we can set it up once in a while ... for important occasions and depending on the day", "one line through every room, yeah, I like that", "we can put a lot of Easter eggs", and of the colors "I liked almost all of the new ones ... we can start with these now". A yes to build, not to install. An install still needs his own message.

What can start now, and what has to wait for his layout (number 27 on https://claude.ai/artifact/AsWW1CKFjy2TMC8gyX9Xzg):

| | Start now | Wait |
|---|---|---|
| Colors | all of it. They change no position | nothing |
| Icon | the pictures and the switch | nothing |
| Surprises | fireworks, fish and snow on Home's picture | the ones on the line |
| One line | nothing | all of it: the line is the skeleton of the new layout |

## 1. Colors: Lake light first

Each room is one hour over Home's lake: Watch dawn, Deck morning, Lookout the real sky, Purse after rain, Galley late sun, Log dusk. The color falls in from the top and fades down the page. All values, for the three looks, light and black: `docs/design/shared/colors.json` (`g` page, `i` and `i2` words, `a` and `b` the room's two colors for words, `f` four stronger ones for the picture).

**Light**

| Room | page, top to bottom | words | small words | first color | second color | picture |
|---|---|---|---|---|---|---|
| Watch | #FFC2D2 #FFE6E4 #FFFAF6 | #33122A | #7A4A62 | #A81A58 | #6440B4 | #E0457F #9A7BE0 #F29AB8 #5C6FD6 |
| Deck | #A3D6FF #DCEFFF #F9FCFF | #0A1E40 | #324E74 | #0846BE | #006478 | #1B62E8 #19AFC4 #7AB6F5 #0A2F86 |
| Purse | #A9E8D5 #DDF4EA #F9FDFB | #06302C | #335A54 | #006A57 | #205FA6 | #0E9E82 #3E8FDB #7FD8BC #0B5E7C |
| Galley | #FFDB55 #FFF1BF #FFFCF3 | #3A2600 | #6E5520 | #7C5400 | #A62463 | #E8B400 #D2437F #F7D154 #8C6200 |
| Log | #D0BDFF #EDE0FF #FEF9FD | #241047 | #523D7C | #561CC0 | #A01A6D | #6A2FE0 #D23C96 #A78BF5 #3A1A8C |

**Black**

| Room | page, top to bottom | words | small words | first color | second color | picture |
|---|---|---|---|---|---|---|
| Watch | #5A1C44 #220D26 #050307 | #FFEAF1 | #C9A3B8 | #FF9CBC | #C5ABFF | #FF86B0 #B596FF #FFC0D3 #8FA0FF |
| Deck | #0D468F #071D40 #01040A | #EAF4FF | #B2C9E4 | #86C4FF | #6FE3E8 | #4C9BFF #45CFDA #A6D3FF #2C62D6 |
| Purse | #0A574D #062823 #010605 | #E6FBF4 | #B0D3C9 | #7DE6C5 | #92C6FF | #38CFA6 #62AEF5 #9BEBD2 #2A8FB0 |
| Galley | #5C4300 #2C2004 #070501 | #FFF6DC | #DBCB9F | #FFDA5E | #FF9DC0 | #FFD23C #FF82B0 #FFE896 #C79A1E |
| Log | #3D2694 #1B1140 #05030B | #F3EDFF | #B7A9DB | #C6ABFF | #FF9BD6 | #A47CFF #FF7AC6 #CDB8FF #6E5BE8 |

- **The room's name and door take the first color, the big word and the action word the second.** So two big things never share one
- **The page is a gradient of the three stops** at 0, 36% and 82%. In black the first stop is the room's color, very dark, and the last is nearly black. Over it, from the top, lies a wide soft light in the second color (10%, in black 12%; in the Galley pale yellow, 75% and 30%) that drifts from one side to the other in 26 s. Move it with Core Animation, not a drawing clock, and stop it with Reduce Motion or Low Power Mode
- **The Lookout keeps its live sky**, only with fuller colors (`SKY` in the board, by hour). Words on it are white
- **Home** keeps the town and its sky. Its words take the ink of the hour
- **Tess wears the room's first color** in a room, as today, and Ember on Home. Nothing else comes near Ember. Her new shape may change this once he picks one
- **Money** amounts stay in the ink, never one of the two colors
- *Painted rooms* and *Two glazes* are two more looks he can switch to. Lake light is what he gets without choosing
- **Where:** a new `Look` can't hold this, because every room has its own page color. Add a small table beside `Looks.swift`, one row per room, and let `ThemedBackground` read the room in front. `LookAccents` then come from the same row. `RoomColor.otherRooms` needs the new first colors, so rooms he makes keep their distance. The closest two rooms were measured for all three looks (Lab distance), see the end of this page
- **Turning from room to room:** the page colors mix as far as the picture has moved. Reduce Motion: at once
- **Reading it:** every word is at least 4.5 to 1 on the plain page. Under the soft light at the very top it drops to between 4.1 and 6.2 for the small ink, and as low as 3.8 for the two colors. So the smallest text up there takes the main ink, and the second color is for big words lower down. Check again on the phone, also with Increase Contrast
- **Settings has no room.** It wears the page and inks of the room he came from, so changing the look there shows what it does. From Home, the plain page
- **Rooms he makes:** indigo in black is `#778AE3`, pine in light `#344D2F`, magenta `#851964` and `#EC75B7`, so each stays 20 or more from every room
- **Built** on `claude/lake-light`, `fc1c028d`, by the centerpieces thread. Not compiled yet

## 2. The icon: the town in tiles, changed for a day that matters

- **Five pictures**, drawn in the board (`icon.town(g, size, n, t, scene)`): evening (the one he sees most), day, night with the moon, snow, New Year. Each needs its light, dark and tinted version. Export at 1024
- **What iOS allows** (checked December 30): no moving icon; `setAlternateIconName` works only while the app is open, and iOS shows its own alert each time. So it must be rare
- **When it changes:** he opens the app, today is special, and it hasn't changed today. Special days, first list: December 31 and January 1; a day it snows where he is (from the forecast already on the phone); the first day of a season. The next time he opens it on an ordinary day it goes back
- **At most two changes a week**, so the alert stays a nice surprise. A switch in settings: "By the day", or one picture he keeps
- Never from health, calendar, body, calories, location by name, or money
- The widget with the same town can follow the hour, since a widget may (about 40 to 70 updates a day)

## 3. One line through every room (435)

- Every room's picture has a line in it: the shore, the bar, the rail, the month's slope, the night's temperatures, the ground. Shapes in the board, `LNS`
- Going to another room: the picture folds down into its line (0.34 s), the line bends into the next room's line, and the next picture stands up out of it. 1.15 s in all, and a finger can hold it anywhere on the way
- In the new layout this line is the skeleton's line (`layers.md`), so it is built once, with it

## 4. Surprises (437, "lots of them")

Rules for all: nothing announces them, nothing counts them, never twice in a day, none during a live mode, none in the Purse, none that says something untrue. Reduce Motion: a still picture of it, or nothing.

**Drawn, can be built now, on Home:** fireworks over the lake at midnight on New Year's Eve; a fish when he taps the water, and now and then something larger; snow on the roofs when it really snows.

**Ideas for the next drawings**, one at a time, on the new layout:

1. Pull the line far and let go: it rings, one soft touch in the hand, and everything on it hops
2. The first time a weight is on the bar, the plates ring one after the other
3. Say "good night": the windows in the town go dark one by one, hers last
4. Rain and sun at once in the forecast: a rainbow stands on the line for as long as it lasts
5. The town's moon has tonight's real shape
6. On the shortest day of the year the sun only just clears the lake. On the longest it doesn't want to set
7. A note he hasn't opened in a year blinks once when he goes past it
8. All to dos done: the line goes quite flat, and Tess lies down on it
9. On a Friday the 13th Tess hides behind the big word and looks out
10. Drop Tess on her own name and she sneezes

## How far apart the rooms are

The two closest first colors in each look. The rule is 20 or more.

| Look | light | black |
|---|---|---|
| Lake light | Deck and Log, 30 | Deck and Log, 31 |
| Painted rooms | Purse and Log, 20 | Deck and Log, 20 |
| Two glazes | Deck and Log, 17 | Deck and Log, 21 |

Lake light is clear. Two glazes breaks the rule in light (Deck and Log), and Painted rooms sits right on it, so both need a small change to the Log before he can switch to them. UI and UX does that.
