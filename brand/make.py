#!/usr/bin/env python3
"""Draws Solen's mark, a double spiral in one line, and writes the files made from it.   usage: brand/make.py
The same line is in ui/Sources/Mark.swift, where the address bar bends into it."""
import json, math, pathlib
from PIL import Image, ImageDraw
HERE = pathlib.Path(__file__).resolve().parent
LIGHT, DARK = ("#ffffff", "#33505f"), ("#33505f", "#f0e3cb")  # ground, line
WIDTH = 11  # of the line; the spiral is 140 high, an icon shows 184 around it

def points():
    """From the inside of the upper spiral to the middle, then the same turned by half a circle."""
    upper = []
    for i in range(241):
        k = i / 240; angle = math.pi / 2 + (1 - k) * 1.3 * 2 * math.pi; r = 11.5 + 23.5 * k ** 1.15
        upper.append((r * math.cos(angle), r * math.sin(angle) - 35))
    line = upper + [(-x, -y) for x, y in reversed(upper[:-1])]
    c, s = math.cos(-.3), math.sin(-.3)
    return [(x * c - y * s, x * s + y * c) for x, y in line]

def svg(ground, line, corner=0):
    path = "M" + "L".join(f"{x + 92:.2f} {y + 92:.2f}" for x, y in points())
    back = f'<rect width="184" height="184" rx="{corner}" fill="{ground}"/>' if ground else ""
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 184 184">{back}<path d="{path}" fill="none" stroke="{line}" stroke-width="{WIDTH}" stroke-linecap="round" stroke-linejoin="round"/></svg>\n'

def png(path, ground, line, size=1024):
    big = size * 4; unit = big / 184; image = Image.new("RGB", (big, big), ground); draw = ImageDraw.Draw(image); r = WIDTH * unit / 2
    dots = [((x + 92) * unit, (y + 92) * unit) for x, y in points()]
    for (x1, y1), (x2, y2) in zip(dots, dots[1:]):
        steps = max(1, int(math.dist((x1, y1), (x2, y2)) / (r / 40)))
        for i in range(steps + 1):
            x, y = x1 + (x2 - x1) * i / steps, y1 + (y2 - y1) * i / steps
            draw.ellipse((x - r, y - r, x + r, y + r), fill=line)
    image.resize((size, size), Image.LANCZOS).save(path, optimize=True)

def main():
    (HERE / "solen-light.svg").write_text(svg(*LIGHT, 41)); (HERE / "solen-dark.svg").write_text(svg(*DARK, 41)); (HERE / "solen-mark.svg").write_text(svg(None, "currentColor"))
    icon = HERE / "Assets.xcassets/AppIcon.appiconset"; icon.mkdir(parents=True, exist_ok=True)
    looks = [("light", LIGHT, None), ("dark", DARK, "dark"), ("tinted", ("#000000", "#ffffff"), "tinted")]
    for name, colours, _ in looks: png(icon / f"{name}.png", *colours)
    info = {"author": "xcode", "version": 1}
    (HERE / "Assets.xcassets/Contents.json").write_text(json.dumps({"info": info}, indent=1) + "\n")
    (icon / "Contents.json").write_text(json.dumps({"images": [{"filename": f"{name}.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"} | ({"appearances": [{"appearance": "luminosity", "value": look}]} if look else {}) for name, _, look in looks], "info": info}, indent=1) + "\n")
    ground = HERE / "Assets.xcassets/Ground.colorset"; ground.mkdir(exist_ok=True)
    def colour(text): return {"color": {"color-space": "srgb", "components": {"red": "0x" + text[1:3], "green": "0x" + text[3:5], "blue": "0x" + text[5:7], "alpha": "1.000"}}}
    (ground / "Contents.json").write_text(json.dumps({"colors": [{"idiom": "universal"} | colour(LIGHT[0]), {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}]} | colour(DARK[0])], "info": info}, indent=1) + "\n")
main()
