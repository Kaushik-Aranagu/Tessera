#!/usr/bin/env python3
"""The town as the app icon (sheet 433): five pictures, each light, dark and tinted, 1024 px, into the asset catalog.

A port of `icon.town` in the r66 board. She is the sun, half in the lake, or the moon. Run from the repo's top folder:
    python3 docs/design/icon/town/make.py
"""
import json
import math
import os

from PIL import Image, ImageDraw

SIZE, SCALE, N = 1024, 2, 22
HORIZON = 15
OUT = "Resources/Assets.xcassets"
# sky top, middle, horizon; the gap between tiles; her first and second color; the houses
LOOKS = {
    "day": ("#2E74C0", "#79B4E4", "#D6E9EE", "#1E4470", (255, 206, 74), (255, 150, 40), (30, 52, 84)),
    "eve": ("#4B3F9A", "#D65C86", "#FFA24E", "#3A2550", (255, 200, 68), (255, 92, 46), (44, 26, 74)),
    "night": ("#0A0D2C", "#1C2358", "#3E3A78", "#05060F", (255, 247, 224), (232, 214, 190), (14, 14, 40)),
    "snow": ("#3A4468", "#6D7AA2", "#B9C0D6", "#1E2438", (255, 250, 238), (236, 226, 214), (46, 50, 80)),
    "year": ("#080A26", "#191C4E", "#3A2F6C", "#05060F", (255, 247, 224), (232, 214, 190), (14, 14, 40)),
}
STARS = {(2, 3), (5, 6), (17, 2), (19, 6), (15, 4), (3, 9), (20, 10)}
# x, y, how far it has opened, color
FIREWORKS = [(3.8, 4.6, 0.45, (255, 120, 96)), (18.2, 3.8, 0.4, (126, 186, 255)),
             (17.4, 9.4, 0.32, (255, 206, 96)), (4.4, 9.8, 0.3, (214, 140, 236))]


def hexed(value):
    return tuple(int(value[i:i + 2], 16) for i in (1, 3, 5))


def mix(a, b, k):
    return tuple(p + (q - p) * k for p, q in zip(a, b))


def smooth(k):
    k = min(max(k, 0), 1)
    return k * k * (3 - 2 * k)


def town(scene, around=1.0):
    """`around` dims everything but her and what shines, for the dark and the tinted versions."""
    look = LOOKS[scene]
    top, middle, low = (hexed(v) for v in look[:3])
    evening, day = scene == "eve", scene == "day"
    dark = not evening and not day
    cx, cy = 11, 12.6 if evening else 7.6 if day else 7.8
    radius = 6.6 if evening else 5.4 if day else 5.2
    houses = ([(0, 3, 4.2, 1), (3, 2, 2.4, 0), (17, 2, 3, 0), (19, 3, 5, 1)] if evening
              else [(0, 4, 3.4, 1), (4, 3, 5.6, 0), (15, 4, 4.6, 0), (19, 3, 3, 1)])
    big = SIZE * SCALE
    side = big / N
    image = Image.new("RGB", (big, big), tuple(round(v * around) for v in hexed(look[3])))
    draw = ImageDraw.Draw(image)
    for y in range(N):
        for x in range(N):
            px, py = x + 0.5, y + 0.5
            if y < HORIZON:
                part = y / HORIZON
                tone = mix(top, middle, part / 0.55) if part < 0.55 else mix(middle, low, (part - 0.55) / 0.45)
            else:
                tone = mix(mix(low, top, 0.35), top, (y - HORIZON) / (N - HORIZON))
            away = math.hypot(px - cx, py - cy)
            shines = y < HORIZON and away < radius
            if y < HORIZON:
                if away < radius:
                    lean = (px - cx + py - cy) / radius / 2
                    tone = mix(look[4], look[5], smooth((0.2 if evening else 0.5) + lean))
                else:
                    glow = (0.3 if day else 0.55) * (1 - (away - radius) / 5)
                    tone = mix(tone, (120, 118, 190) if dark else (255, 190, 110), max(0, glow))
                if scene in ("night", "year") and (x, y) in STARS and away > radius + 1.5:
                    tone, shines = (255, 250, 235), True
                if scene == "year" and away > radius:
                    for fx, fy, open_, color in FIREWORKS:
                        ring = 4.4 * (1 - (1 - open_) ** 3)
                        far = math.hypot(px - fx, py - fy - open_ * open_ * 1.5)
                        ray = (round(math.atan2(py - fy, px - fx) * 4.6) + 99) % 2 == 0
                        if (abs(far - ring) < 0.62 and ray) or abs(far - ring * 0.55) < 0.4:
                            tone, shines = mix(tone, color, (1 - open_) ** 0.5), True
                if scene == "snow" and away > radius and int(x * 7.3 + y * 13.1 + x * y * 3.7) % 17 == 0:
                    tone, shines = (248, 250, 255), True
            elif abs(px - cx) < radius * (1 - (y - HORIZON) * 0.09):
                if abs(math.sin(x * 12.9 + y * 78.2) * 437.5) % 1 > 0.42:
                    light = (230, 222, 214) if dark else (255, 226, 150) if day else (255, 190, 96)
                    tone = mix(tone, light, 0.62 - (y - HORIZON) * 0.06)
            for left, width, height, lit in houses:
                roof = HORIZON - height
                if not (left < px < left + width and math.ceil(roof) - 1 <= y < HORIZON):
                    continue
                centre = left + width / 2
                slope = abs(px - centre) / (width / 2)
                if y < roof - 1 + slope * 1.2:
                    continue
                tone, shines = look[6], False
                if scene == "snow" and y < roof + slope * 1.2:
                    tone, shines = (238, 242, 252), True
                if x == int(centre) and y == math.ceil(roof) + 1 and not day and (lit or dark):
                    tone, shines = (255, 214, 110), True
            if scene == "snow" and y == HORIZON - 1 and not any(h[0] < px < h[0] + h[1] for h in houses):
                tone = mix(tone, (238, 242, 252), 0.7)
            if not shines:
                tone = tuple(v * around for v in tone)
            pad = side * 0.055
            box = (x * side + pad, y * side + pad, (x + 1) * side - pad, (y + 1) * side - pad)
            draw.rounded_rectangle(box, side * 0.14, fill=tuple(round(v) for v in tone))
    eye = cy - (2.7 if evening else 0.9)
    for across in (-1.9, 1.9):
        draw.ellipse(((cx + across - 0.62) * side, (eye - 1.05) * side, (cx + across + 0.62) * side,
                      (eye + 1.05) * side), fill="#2A2338" if dark else "#3A1420")
    return image.resize((SIZE, SIZE), Image.LANCZOS)


def tinted(scene):
    """Gray on black: iOS puts his tint over it."""
    gray = town(scene, 0.42).convert("L")
    return gray.point(lambda v: min(255, round((v / 255) ** 1.1 * 275))).convert("RGB")


def save(name, light, dark, tint):
    folder = os.path.join(OUT, name + ".appiconset")
    os.makedirs(folder, exist_ok=True)
    images = []
    for suffix, picture, appearance in (("", light, None), ("-dark", dark, "dark"), ("-tinted", tint, "tinted")):
        filename = f"town-{name.lower()}{suffix}-1024.png"
        picture.convert("RGB").save(os.path.join(folder, filename), optimize=True)
        entry = {"filename": filename, "idiom": "universal", "platform": "ios", "size": "1024x1024"}
        if appearance:
            entry["appearances"] = [{"appearance": "luminosity", "value": appearance}]
        images.append(entry)
    with open(os.path.join(folder, "Contents.json"), "w") as file:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, file, indent=2, sort_keys=True)
        file.write("\n")


if __name__ == "__main__":
    night = town("night")
    # The one he sees most. On a dark Home Screen its night is the same town with the moon.
    save("AppIcon", town("eve"), night, tinted("eve"))
    save("IconDay", town("day"), town("day", 0.6), tinted("day"))
    save("IconNight", night, night, tinted("night"))
    save("IconSnow", town("snow"), town("snow", 0.55), tinted("snow"))
    save("IconYear", town("year"), town("year"), tinted("year"))
