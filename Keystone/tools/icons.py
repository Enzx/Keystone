"""Draws the addon list icons of Keystone and its plugins (Keystone/Media/Icons/*.tga, needs Pillow).

Every icon is the same tile: a dark slate square with rounded corners in a bronze rim, and a glyph in the addon's
own color (the core: a gold keystone in its arch). Drawn at 8x and scaled down, so the edges stay soft. Each TOC
points at its icon with ## IconTexture.

    python Keystone/tools/icons.py            write the icons
    python Keystone/tools/icons.py --sheet P  also write a preview sheet (PNG) to P
"""
import math
import os
import struct
import sys

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Media", "Icons")
SIZE = 64
S = 512  # drawing size

BG_TOP, BG_BOTTOM = (46, 52, 66), (18, 20, 27)
RIM, RIM_LIGHT, RIM_DARK = (176, 132, 70), (236, 196, 120), (92, 64, 30)


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c)


def tile():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    grad = Image.new("RGBA", (S, S))
    gd = ImageDraw.Draw(grad)
    for y in range(S):
        t = y / (S - 1)
        gd.line([(0, y), (S, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)) + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle((14, 14, S - 15, S - 15), radius=92, fill=255)
    img.paste(grad, (0, 0), mask)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((14, 14, S - 15, S - 15), radius=92, outline=RIM_DARK + (255,), width=26)
    d.rounded_rectangle((20, 20, S - 21, S - 21), radius=86, outline=RIM + (255,), width=14)
    d.rounded_rectangle((24, 24, S - 25, S - 25), radius=82, outline=RIM_LIGHT + (255,), width=4)
    return img, d


def rot(points, cx, cy, deg):
    a = math.radians(deg)
    ca, sa = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * ca - (y - cy) * sa, cy + (x - cx) * sa + (y - cy) * ca) for x, y in points]


# Glyphs: each draws on d in color c (an RGB tuple). -----------------------------------------------------------------
def keystone(d, c):
    stone = shade(c, 0.55)
    d.arc((100, 168, 412, 480), 180, 360, fill=stone + (255,), width=58)
    d.polygon([(178, 118), (334, 118), (300, 268), (212, 268)], fill=c + (255,), outline=shade(c, 0.4) + (255,))
    d.line([(212, 268), (300, 268)], fill=shade(c, 0.4) + (255,), width=6)
    d.polygon([(196, 134), (316, 134), (310, 160), (202, 160)], fill=shade(c, 1.15) + (255,))


def action_bars(d, c):
    for row in range(2):
        for col in range(3):
            x, y = 116 + col * 100, 176 + row * 100
            d.rounded_rectangle((x, y, x + 80, y + 80), radius=16, fill=(c if (row + col) % 2 == 0 else shade(c, 0.6)) + (255,))


def adapters(d, c):
    d.rectangle((214, 120, 240, 200), fill=shade(c, 0.8) + (255,))
    d.rectangle((272, 120, 298, 200), fill=shade(c, 0.8) + (255,))
    d.rounded_rectangle((180, 190, 332, 320), radius=26, fill=c + (255,))
    d.rectangle((244, 318, 268, 410), fill=shade(c, 0.7) + (255,))


def chat(d, c):
    d.rounded_rectangle((104, 136, 408, 330), radius=62, fill=c + (255,))
    d.polygon([(168, 316), (148, 404), (250, 324)], fill=c + (255,))
    for x in (186, 256, 326):
        d.ellipse((x - 22, 211, x + 22, 255), fill=BG_BOTTOM + (255,))


def classic_extras(d, c):
    d.rounded_rectangle((232, 104, 280, 146), radius=8, fill=c + (255,))
    d.ellipse((136, 150, 376, 390), outline=c + (255,), width=28)
    d.line([(256, 270), (256, 196)], fill=c + (255,), width=22)
    d.line([(256, 270), (316, 300)], fill=shade(c, 0.75) + (255,), width=18)
    d.ellipse((240, 254, 272, 286), fill=c + (255,))


def combat_log(d, c):
    for deg in (45, -45):
        blade = [(244, 96), (268, 96), (268, 330), (256, 360), (244, 330)]
        d.polygon(rot(blade, 256, 256, deg), fill=c + (255,))
        guard = [(206, 330), (306, 330), (306, 350), (206, 350)]
        d.polygon(rot(guard, 256, 256, deg), fill=shade(c, 0.7) + (255,))
        grip = [(246, 350), (266, 350), (266, 410), (246, 410)]
        d.polygon(rot(grip, 256, 256, deg), fill=shade(c, 0.55) + (255,))


def dev(d, c):
    d.line([(204, 170), (124, 256), (204, 342)], fill=c + (255,), width=34, joint="curve")
    d.line([(308, 170), (388, 256), (308, 342)], fill=c + (255,), width=34, joint="curve")
    d.line([(284, 142), (228, 370)], fill=shade(c, 0.8) + (255,), width=30)


def media(d, c):
    for i, k in enumerate((0.5, 0.75, 1.0)):
        y = 300 - i * 62
        d.polygon([(256, y - 70), (386, y), (256, y + 70), (126, y)], fill=shade(c, k) + (255,),
                  outline=shade(c, 0.35) + (255,))


def minimap(d, c):
    d.ellipse((124, 124, 388, 388), outline=c + (255,), width=26)
    d.polygon([(256, 150), (288, 256), (224, 256)], fill=c + (255,))
    d.polygon([(256, 362), (288, 256), (224, 256)], fill=shade(c, 0.5) + (255,))
    d.ellipse((240, 240, 272, 272), fill=BG_BOTTOM + (255,))


def panes(d, c):
    d.rounded_rectangle((112, 124, 336, 304), radius=18, outline=shade(c, 0.7) + (255,), width=22)
    d.rectangle((112, 124, 336, 162), fill=shade(c, 0.7) + (255,))
    d.rounded_rectangle((176, 206, 400, 386), radius=18, fill=c + (255,))
    d.rectangle((176, 206, 400, 244), fill=shade(c, 0.7) + (255,))


def raid_frames(d, c):
    fills = (0.9, 0.55, 1.0, 0.7, 1.0, 0.35, 0.8, 1.0, 0.6)
    for i, f in enumerate(fills):
        col, row = i % 3, i // 3
        x, y = 112 + col * 100, 136 + row * 84
        d.rounded_rectangle((x, y, x + 88, y + 68), radius=10, fill=shade(c, 0.3) + (255,))
        d.rounded_rectangle((x, y, x + int(88 * f), y + 68), radius=10, fill=shade(c, 0.6 + 0.4 * f) + (255,))


def status_bar(d, c):
    d.rounded_rectangle((92, 214, 420, 298), radius=20, outline=c + (255,), width=16)
    for i, k in enumerate((1.0, 0.8, 0.6)):
        x = 118 + i * 96
        d.rounded_rectangle((x, 238, x + 82, 274), radius=8, fill=shade(c, k) + (255,))


def unit_frames(d, c):
    d.ellipse((92, 160, 220, 288), fill=c + (255,))
    d.ellipse((126, 186, 186, 246), fill=shade(c, 0.55) + (255,))
    d.rounded_rectangle((236, 172, 420, 226), radius=12, fill=c + (255,))
    d.rounded_rectangle((236, 240, 380, 272), radius=10, fill=shade(c, 0.6) + (255,))
    d.rounded_rectangle((92, 316, 420, 344), radius=10, fill=shade(c, 0.45) + (255,))


def xp_bar(d, c):
    d.polygon([(256, 108), (346, 214), (292, 214), (292, 282), (220, 282), (220, 214), (166, 214)], fill=c + (255,))
    d.rounded_rectangle((92, 318, 420, 380), radius=18, outline=c + (255,), width=14)
    d.rounded_rectangle((112, 336, 300, 362), radius=8, fill=shade(c, 0.8) + (255,))


ICONS = [
    ("Keystone", "F0C45A", keystone),
    ("ActionBars", "6FB7FF", action_bars),
    ("Adapters", "B4A0FF", adapters),
    ("Chat", "7FD6A0", chat),
    ("ClassicExtras", "FFB36B", classic_extras),
    ("CombatLog", "FF7A6B", combat_log),
    ("Dev", "A8B3C4", dev),
    ("Media", "F08FD0", media),
    ("Minimap", "6FD3D8", minimap),
    ("Panes", "9FB4FF", panes),
    ("RaidFrames", "7BE38A", raid_frames),
    ("StatusBar", "E8D36F", status_bar),
    ("UnitFrames", "FF9F7A", unit_frames),
    ("XPBar", "C79BFF", xp_bar),
]


def draw(fn, color):
    img, d = tile()
    fn(d, rgb(color))
    return img.resize((SIZE, SIZE), Image.LANCZOS)


def write_tga(path, img):
    """32-bit uncompressed TGA, rows stored bottom first (as bars.py writes them)."""
    w, h = img.size
    px = img.load()
    data = bytearray()
    for y in range(h - 1, -1, -1):
        for x in range(w):
            r, g, b, a = px[x, y]
            data += bytes((b, g, r, a))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(path, "wb") as f:
        f.write(header + bytes(data))


def main(argv):
    os.makedirs(OUT, exist_ok=True)
    drawn = []
    for name, color, fn in ICONS:
        img = draw(fn, color)
        write_tga(os.path.join(OUT, name + ".tga"), img)
        drawn.append((name, img))
    if "--sheet" in argv:
        path = argv[argv.index("--sheet") + 1]
        cell = 160
        sheet = Image.new("RGBA", (cell * 7, cell * 2), (30, 30, 34, 255))
        for i, (name, img) in enumerate(drawn):
            big = img.resize((128, 128), Image.LANCZOS)
            sheet.paste(big, ((i % 7) * cell + 16, (i // 7) * cell + 16), big)
        sheet.save(path)
    print("wrote %d icons to %s" % (len(drawn), os.path.normpath(OUT)))


if __name__ == "__main__":
    main(sys.argv[1:])
