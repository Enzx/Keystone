"""Draws Keystone's bar textures (Keystone/Media/Bars/*.tga).

Every texture is grey: the game tints a bar texture with the bar's color, so white keeps the color as set and darker
greys shade it. A bar shows its texture cropped, not squashed: as the bar empties, the left part stays put, so marks
along the width (ticks) stay at the same share of the bar.

    python Keystone/tools/bars.py            write the textures
    python Keystone/tools/bars.py --sheet P  also write a preview sheet (PNG, needs Pillow) to P
    python Keystone/tools/bars.py --check    check the files against Media.BAR_TEXTURES (run by check.py)
"""
import math
import os
import random
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Media", "Bars")
W, H = 256, 32          # most textures change top to bottom only
WIDE = 512              # those with marks along the width


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def mix(a, b, t):
    return a + (b - a) * t


def sample(fn, y, n=4):
    """fn at y (0 top .. 1 bottom), averaged over the texel so edges stay soft."""
    return sum(fn((y + (i + 0.5) / n) / H) for i in range(n)) / n


# Profiles: brightness (0..1) by height (0 top, 1 bottom). ------------------------------------------------------------
def soft(y):
    return mix(1.0, 0.78, smooth(y))


def satin(y):
    return 0.80 + 0.20 * math.exp(-((y - 0.3) / 0.24) ** 2) - 0.08 * smooth((y - 0.6) / 0.4)


def gloss(y):
    if y < 0.5:
        return mix(1.0, 0.93, y / 0.5)
    return mix(0.76, 0.86, (y - 0.5) / 0.5)


def bevel(y):
    px = 1.0 / H
    if y < 3 * px:
        return 1.0
    if y > 1 - 3 * px:
        return 0.55
    return mix(0.90, 0.84, y)


def tube(y):
    s = math.sin(math.pi * min(1.0, max(0.0, y)))
    lit = math.exp(-((y - 0.34) / 0.18) ** 2)
    return 0.58 + 0.30 * s ** 0.7 + 0.12 * lit


def inset(y):
    return mix(0.62, 0.98, smooth(y / 0.85))


def lined(y):
    row = int(y * H)
    base = mix(0.98, 0.84, y)
    return base * (0.84 if row % 4 == 3 else 1.0)


PROFILES = [
    ("Soft", soft),
    ("Satin", satin),
    ("Gloss", gloss),
    ("Bevel", bevel),
    ("Tube", tube),
    ("Inset", inset),
    ("Lined", lined),
]


# Textures with detail along the width. -------------------------------------------------------------------------------
def brushed():
    rnd = random.Random(7)
    w, h = WIDE, 64
    rows = []
    for y in range(h):
        # each row: a few slow waves of its own, so the streaks run lengthwise
        waves = [(rnd.uniform(0.5, 4), rnd.uniform(0, 2 * math.pi), rnd.uniform(0.02, 0.05)) for _ in range(3)]
        grain = rnd.uniform(-0.06, 0.06)
        base = mix(0.98, 0.80, smooth(y / (h - 1)))
        row = []
        for x in range(w):
            u = x / w
            v = sum(a * math.sin(2 * math.pi * f * u + p) for f, p, a in waves) + grain
            row.append(base + v)
        rows.append(row)
    return w, h, rows


def ticks():
    w, h = WIDE, 32
    rows = []
    for y in range(h):
        base = sample(soft, y)
        row = []
        for x in range(w):
            share = x / w * 10
            d = abs(share - round(share)) * w / 10  # texels to the nearest tenth
            mark = round(share) not in (0, 10) and d < 1.0 and 3 <= y < h - 3
            row.append(base * (0.62 if mark else 1.0))
        rows.append(row)
    return w, h, rows


def stripes():
    w, h = WIDE, 32
    rows = []
    for y in range(h):
        base = sample(soft, y)
        row = []
        for x in range(w):
            t = ((x + y) % 32) / 32
            band = smooth(abs(t - 0.5) * 4 - 0.6)  # soft-edged diagonal bands
            row.append(base * mix(0.88, 1.0, band))
        rows.append(row)
    return w, h, rows


DETAILED = [("Brushed", brushed), ("Ticks", ticks), ("Stripes", stripes)]


def profile_texture(fn):
    col = [sample(fn, y) for y in range(H)]
    return W, H, [[v] * W for v in col]


def write_tga(path, w, h, rows):
    """32-bit uncompressed TGA, rows stored bottom first (the default every loader reads)."""
    data = bytearray()
    for y in range(h - 1, -1, -1):
        for v in rows[y]:
            g = int(round(max(0.0, min(1.0, v)) * 255))
            data += bytes((g, g, g, 255))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, w, h, 32, 8)
    with open(path, "wb") as f:
        f.write(header + bytes(data))


def textures():
    for name, fn in PROFILES:
        yield name, profile_texture(fn)
    for name, fn in DETAILED:
        yield name, fn()


def sheet(path, made, scale=2):
    """Each texture as a frame would show it: health over power, a cast bar beside, full and partly empty."""
    from PIL import Image, ImageDraw
    bars = [((61, 184, 92), 0, 20), ((51, 102, 230), 21, 8)]  # color, top, height: health over power
    cast = ((230, 179, 51), 14)
    bw, rowh = 200, 44
    img = Image.new("RGB", ((90 + 3 * (bw + 16)) * scale, (rowh * len(made) + 12) * scale), (24, 24, 27))
    d = ImageDraw.Draw(img)

    def draw(src, w, h, rgb, x, y, bh, fill):
        S = scale
        d.rectangle(((x - 1) * S, (y - 1) * S, (x + bw + 1) * S - 1, (y + bh + 1) * S - 1), fill=(8, 8, 9))
        d.rectangle((x * S, y * S, (x + bw) * S - 1, (y + bh) * S - 1), fill=(20, 20, 23))
        fw = int(bw * fill)
        crop = src.crop((0, 0, max(1, int(w * fill)), h)).resize((fw * S, bh * S), Image.LANCZOS)
        img.paste(Image.merge("RGB", [crop.point(lambda p, c=c: p * c // 255) for c in rgb]), (x * S, y * S))

    for i, (name, (w, h, rows)) in enumerate(made):
        src = Image.new("L", (w, h))
        src.putdata([int(max(0, min(1, v)) * 255) for row in rows for v in row])
        top = 8 + i * rowh
        d.text((8 * scale, (top + 10) * scale), name, fill=(220, 220, 220))
        for col, fill in enumerate((1.0, 0.55)):
            x = 90 + col * (bw + 16)
            for rgb, dy, bh in bars:
                draw(src, w, h, rgb, x, top + dy, bh, fill)
        draw(src, w, h, cast[0], 90 + 2 * (bw + 16), top + 7, cast[1], 0.7)
    img.save(path)


def check():
    """Every name in Media.BAR_TEXTURES has its file here, as a texture the game can load, and the other way round."""
    import re
    with open(os.path.join(HERE, "..", "UI", "Media.lua"), encoding="utf-8") as f:
        media = f.read()
    m = re.search(r"Media\.BAR_TEXTURES = \{([^}]*)\}", media)
    listed = re.findall(r'"([^"]+)"', m.group(1)) if m else []
    drawn = [name for name, _ in PROFILES + DETAILED]
    problems = []
    if listed != drawn:
        problems.append("Media.BAR_TEXTURES %s is not the textures bars.py draws %s" % (listed, drawn))
    for name in listed:
        path = os.path.join(OUT, name + ".tga")
        if not os.path.isfile(path):
            problems.append("missing " + path)
            continue
        with open(path, "rb") as f:
            head = f.read(18)
        kind, w, h, depth = head[2], *struct.unpack("<HH", head[12:16]), head[16]
        if kind != 2 or depth != 32 or w & (w - 1) or h & (h - 1):
            problems.append("%s: not a 32-bit uncompressed TGA with power-of-two sides" % path)
    for line in problems:
        print(line)
    print("%d bar textures, %d problems" % (len(listed), len(problems)))
    return 1 if problems else 0


def main():
    if "--check" in sys.argv:
        return check()
    os.makedirs(OUT, exist_ok=True)
    made = list(textures())
    for name, (w, h, rows) in made:
        write_tga(os.path.join(OUT, name + ".tga"), w, h, rows)
    if "--sheet" in sys.argv:
        sheet(sys.argv[sys.argv.index("--sheet") + 1], made)
    print("wrote", len(made), "textures to", os.path.normpath(OUT))


if __name__ == "__main__":
    sys.exit(main())
