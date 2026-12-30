#!/usr/bin/env python3
"""RaimkUIForever - generator of the unit frame bar textures (media/unitframes).

Original RaimkUIForever artwork, drawn from scratch with simple math (gradients, arcs).
Usage:
    python3 make_unitframe_textures.py <output folder>            # writes the 20 TGA files
    python3 make_unitframe_textures.py <output folder> --only a,b  # only some files

Every file keeps the exact name, size and opaque area the addon code expects, so the
addon itself does not change. To retouch the look, edit PALETTE or the profile
functions below and run the script again.
"""
import math
import os
import sys

from PIL import Image

# --- Colours ---------------------------------------------------------------------------
# Three stops per bar: the deep shade at the dark end, the body, and the bright end.
PALETTE = {
    "health": ((20, 108, 0), (66, 168, 14), (126, 222, 40)),
    "mana": ((0, 42, 112), (6, 82, 182), (10, 114, 242)),
    "rage": ((112, 0, 0), (192, 8, 4), (252, 100, 64)),
    "energy": ((122, 100, 0), (196, 180, 4), (252, 250, 64)),
    "focus": ((122, 52, 20), (220, 110, 55), (255, 164, 92)),
    "runicpower": ((0, 70, 112), (0, 143, 194), (76, 230, 255)),
    # Neutral health for Class color / reaction tint: grey ramp up to 68 %, as Retail shows the
    # class colours on its health bars (RETAIL_FIT below).
    "neutral": ((0, 0, 0), (86.5, 86.5, 86.5), (173, 173, 173)),
    # Cast bars (0.13.0): cast, channel, cannot-be-interrupted and interrupted/failed.
    "castbar-cast": ((120, 78, 8), (214, 150, 22), (255, 205, 60)),
    "castbar-channel": ((30, 84, 22), (62, 150, 44), (110, 205, 80)),
    "castbar-shield": ((70, 72, 78), (128, 132, 140), (190, 194, 202)),
    "castbar-failed": ((96, 14, 12), (176, 34, 28), (232, 70, 58)),
}

# --- Shape of every file the addon uses ----------------------------------------------------
# dark: the end where the bar is darker; cap: the end with a short rounded shade (or None);
# low: brightness at the dark end (0-1); x0/x1: first/last opaque column.
FILES = {}
for kind in ("energy", "focus", "rage", "runicpower", "mana"):
    FILES["player-%s" % kind] = dict(kind=kind, size=(256, 32), dark="left", cap="right", low=0.45, x0=0, x1=255)
FILES["player-health"] = dict(kind="health", size=(256, 64), dark="left", cap="right", low=0.30, x0=0, x1=255)
for kind in ("energy", "focus", "rage", "runicpower"):
    FILES["target-%s" % kind] = dict(kind=kind, size=(256, 32), dark="left", cap=None, low=0.25, x0=1, x1=246)
FILES["target-health"] = dict(kind="health", size=(256, 64), dark="left", cap=None, low=0.20, x0=0, x1=255)
# Target mana mirrors the player's: bright free end on the left, shaded towards the ring.
FILES["target-mana-mirror"] = dict(kind="mana", size=(256, 32), dark="right", cap="left", low=0.45, x0=0, x1=255)
for kind in ("energy", "focus", "rage", "runicpower", "mana"):
    FILES["tot-%s" % kind] = dict(kind=kind, size=(256, 32), dark="left", cap="right", low=0.45, x0=7, x1=255, rim=13.0)
FILES["tot-health"] = dict(kind="health", size=(256, 32), dark="left", cap="right", low=0.55, x0=0, x1=255)
# 0.11.1: brightness along each bar fitted to the Retail look (RaimkUI in Retail, the user's
# reference, 2026-11-10): low = dark end, ramp = share of the bar it takes to reach full.
RETAIL_FIT = {
    "player-energy": (0.275, 0.9),
    "player-focus": (0.275, 0.9),
    "player-rage": (0.25, 0.9),
    "player-runicpower": (0.275, 0.9),
    "player-mana": (0.2, 0.65),
    "player-health": (0.225, 0.65),
    "target-energy": (0.225, 0.7),
    "target-focus": (0.25, 0.7),
    "target-rage": (0.275, 0.8),
    "target-runicpower": (0.275, 0.8),
    "target-health": (0.2, 0.6),
    "target-mana-mirror": (0.2, 0.65),
    "tot-energy": (0.25, 0.8),
    "tot-focus": (0.275, 0.75),
    "tot-rage": (0.3, 0.9),
    "tot-runicpower": (0.3, 0.9),
    "tot-mana": (0.25, 0.75),
    "tot-health": (0.35, 0.7),
}
for name, (low, ramp) in RETAIL_FIT.items():
    FILES[name]["low"], FILES[name]["ramp"] = low, ramp
# Neutral health (Class color / reaction): Retail draws the class colour on the desaturated
# fill, so the bar keeps its shading (NEUTRAL_RAMP below, up to 68 % grey).
for unit in ("player", "target", "tot"):
    neutral = dict(FILES["%s-health" % unit]); neutral["kind"] = "neutral"
    neutral["low"] = 1.0
    FILES["%s-health-neutral" % unit] = neutral

# Outline of each bar, so it sits in its slot like the frame expects. Edges are given as
# (top, bottom) x positions joined by a straight line, plus rounded corners:
# corners = {"tl"|"tr"|"bl"|"br": radius in pixels}. ring = the end that slides under the
# portrait ring (right on the target, left on the player): no dark rim there, so the bar
# looks full right up to the portrait.
SHAPES = {}
for kind in ("energy", "focus", "rage", "runicpower"):
    SHAPES["target-%s" % kind] = dict(left=(1, 1), right=(241.5, 255), corners={"bl": 4}, ring="right")
    SHAPES["tot-%s" % kind] = dict(left=(12.5, 0), right=(256, 256), corners={"br": 8})
    SHAPES["player-%s" % kind] = dict(left=(0, 0), right=(256, 256), corners={"br": 5}, ring="left")
SHAPES["tot-mana"] = SHAPES["tot-energy"]
# Cast bar fills: a plain rectangle (the bar's own frame draws the edge), no end shade:
# the status bar reveals the texture as the cast advances.
for _cast in ("cast", "channel", "shield", "failed"):
    FILES["castbar-" + _cast] = dict(kind="castbar-" + _cast, size=(256, 32), dark="left", cap=None,
                                     low=0.45, ramp=0.6, x0=0, x1=255)
    SHAPES["castbar-" + _cast] = dict(left=(0, 0), right=(256, 256), corners={}, ring="both")
SHAPES["player-mana"] = SHAPES["player-energy"]
SHAPES["target-mana-mirror"] = dict(left=(0, 0), right=(256, 256), corners={"bl": 5}, ring="right")
# The end under the portrait ring runs to the texture edge: the ring and the game's mask
# cut it, so it can never leave a dark gap before the ring.
SHAPES["target-health"] = dict(left=(0, 0), right=(256, 256), corners={"tl": 6}, ring="right")
SHAPES["player-health"] = dict(left=(0, 0), right=(256, 256), corners={"tr": 7}, ring="left")
SHAPES["tot-health"] = dict(left=(0, 0), right=(256, 256), corners={"tr": 8})
for unit in ("player", "target", "tot"):
    SHAPES["%s-health-neutral" % unit] = SHAPES["%s-health" % unit]


def inside_shape(shape, w, h, x, y):
    """Is the point (x, y) (pixel units, y down) inside the bar outline?"""
    t = y / float(h)
    left = shape["left"][0] + (shape["left"][1] - shape["left"][0]) * t
    right = shape["right"][0] + (shape["right"][1] - shape["right"][0]) * t
    if x < left or x > right:
        return False
    for corner, r in shape["corners"].items():
        cx = left + r if corner[1] == "l" else right - r
        cy = r if corner[0] == "t" else h - r
        out_x = x < cx if corner[1] == "l" else x > cx
        out_y = y < cy if corner[0] == "t" else y > cy
        if out_x and out_y and (x - cx) ** 2 + (y - cy) ** 2 > r * r:
            return False
    return True


def clamp(v):
    return max(0, min(255, int(round(v))))


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


# Retail's shading across the bar height, one value per texture pixel from the edge inwards
# (measured on Retail's fills: the same 10-pixel rim on the 64- and the 32-pixel bars).
RIM = (0.34, 0.39, 0.51, 0.65, 0.75, 0.83, 0.89, 0.94, 0.97, 0.99)
# Retail's class-coloured health along the bar (share of the bar, brightness), measured on
# RaimkUI in Retail (hunter 75..144 of 144 at 3 %..60 %, the user's pictures, 2026-11-10).
NEUTRAL_RAMP = ((0.0, 0.51), (0.03, 0.52), (0.1, 0.56), (0.2, 0.645), (0.3, 0.75), (0.4, 0.85),
                (0.5, 0.94), (0.6, 0.993), (0.65, 1.0), (1.0, 1.0))


def table(points, t):
    """Straight-line interpolation in a list of (position, value) points."""
    for (t0, v0), (t1, v1) in zip(points, points[1:]):
        if t <= t1:
            return v0 + (v1 - v0) * max(t - t0, 0.0) / (t1 - t0)
    return points[-1][1]


def vertical(edge, rim=10.0):
    """Shade across the bar height; edge = pixels from the nearest long edge."""
    pos = edge * len(RIM) / rim - 0.5               # RIM values sit at pixel centres
    if pos >= len(RIM) - 1:
        return 1.0 if pos >= len(RIM) else RIM[-1] + (1 - RIM[-1]) * (pos - len(RIM) + 1)
    if pos <= 0:
        return RIM[0]
    k = int(pos)
    return RIM[k] + (RIM[k + 1] - RIM[k]) * (pos - k)


def horizontal(x, spec):
    """Brightness along the bar: rises from the dark end, flat bright stretch, rounded cap."""
    w = float(spec["x1"] - spec["x0"])
    pos = (x - spec["x0"]) / w                      # 0 at the first opaque column
    from_dark = pos if spec["dark"] == "left" else 1 - pos
    ramp = spec.get("ramp", 0.72)
    if spec["kind"] == "neutral":
        return table(NEUTRAL_RAMP, from_dark)
    light = spec["low"] + (1 - spec["low"]) * smooth(from_dark / ramp)
    return light


def end_shade(shape, w, h, x, y):
    """Thin dark rim along both ends of the bar, following its outline."""
    t = (y + 0.5) / float(h)
    left = shape["left"][0] + (shape["left"][1] - shape["left"][0]) * t
    right = shape["right"][0] + (shape["right"][1] - shape["right"][0]) * t
    from_left, from_right = x + 0.5 - left, right - x - 0.5
    if shape.get("ring") == "both":
        return 1.0
    if shape.get("ring") == "right":
        from_right = 99.0
    elif shape.get("ring") == "left":
        from_left = 99.0
    d = min(from_left, from_right)
    for corner, r in shape["corners"].items():
        cx = left + r if corner[1] == "l" else right - r
        cy = r if corner[0] == "t" else h - r
        if (x < cx if corner[1] == "l" else x > cx) and (y < cy if corner[0] == "t" else y > cy):
            d = min(d, r - math.hypot(x + 0.5 - cx, y + 0.5 - cy))
    rim_px = 3.0
    if d >= rim_px:
        return 1.0
    return 0.40 + 0.60 * smooth(max(d, 0) / rim_px)


def colour(stops, light, rim):
    """Pick the colour for a brightness 0-1 between the three stops, then apply the rim."""
    dark, body, bright = stops
    if light < 0.5:
        a, b, t = dark, body, light / 0.5
    else:
        a, b, t = body, bright, (light - 0.5) / 0.5
    return [(a[i] + (b[i] - a[i]) * t) * rim for i in range(3)]


def fill(spec):
    w, h = spec["size"]
    stops = PALETTE[spec["kind"]]
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    shape = SHAPES[spec["name"]]
    for y in range(h):
        rim = vertical(min(y + 0.5, h - y - 0.5), spec.get("rim", 10.0))
        for x in range(w):
            a = coverage(lambda px_, py_: inside_shape(shape, w, h, px_, py_), x, y)
            if a <= 0:
                continue
            ends = end_shade(shape, w, h, x, y)
            rgb = colour(stops, horizontal(min(max(x, spec["x0"]), spec["x1"]), spec), rim * ends)
            px[x, y] = (clamp(rgb[0]), clamp(rgb[1]), clamp(rgb[2]), clamp(255 * a))
    return img


def coverage(inside, x, y, samples=4):
    """Anti-aliased coverage of a pixel for an inside(x, y) test."""
    hit = 0
    for i in range(samples):
        for j in range(samples):
            if inside(x + (i + 0.5) / samples, y + (j + 0.5) / samples):
                hit += 1
    return hit / float(samples * samples)


def mask(width, height, inside):
    """Masks: black and opaque where the bar shows, transparent elsewhere."""
    img = Image.new("RGBA", (width, height), (255, 255, 255, 0))
    px = img.load()
    for y in range(height):
        for x in range(width):
            a = coverage(inside, x, y)
            if a > 0:
                px[x, y] = (0, 0, 0, clamp(255 * a))
    return img


def ring_edge(y):
    """Where the portrait ring's outer edge crosses a health row (256x64 mask pixels, measured
    in game on both frames, 2026-11-10). The fill stops right there: it follows the ring, so
    no dark crescent shows where the ring curves away. 0.11.2: the bar fill draws above the
    ring in Forever, so it no longer tucks two pixels in (it hid part of the ring)."""
    return -0.00842 * y * y + 0.4463 * y + 0.45


def health_mask(mirror=False):
    """Health (256x64), player side: the portrait end follows the ring (ring_edge), the free
    end reaches the inner edge of the outline with a small bevel at the top corner. Rows
    11.7-52.6 meet the outline above and below. mirror=True gives the target's (and focus's)."""
    # the target's free end had a one-pixel gap where the player's had two
    top, bottom, right = 11.7, 52.6, (254.7 if mirror else 255.3)

    def inside(x, y):
        if mirror:
            x = 256.0 - x
        if y < top or y > bottom or x > right or x < ring_edge(y):
            return False
        return not (x > right - 4 and y < 16.0 + (x - right))    # bevel
    return mask(256, 64, inside)


def mana_mask():
    """Player mana (512x32): rows 6-26, the portrait end leans with the ring
    (137 at the top to 124 at the bottom), the free end is straight at 389."""
    top, bottom, right = 6.0, 26.0, 389.0

    def inside(x, y):
        if y < top or y > bottom or x > right:
            return False
        t = (y - top) / (bottom - top)
        left = 137.0 - 13.0 * (t ** 1.6)       # gentle curve, steeper at the bottom
        return x >= left and not (x > right - 2 and y > bottom - (right - x))
    return mask(512, 32, inside)


MASKS = {"player-health-mask": health_mask, "target-health-mask": lambda: health_mask(True),
         "player-mana-mask": mana_mask}


def save_tga(img, path):
    img.save(path, format="TGA", compression=None)


def main(argv):
    out = argv[1] if len(argv) > 1 else "."
    only = None
    if "--only" in argv:
        only = set(argv[argv.index("--only") + 1].split(","))
    os.makedirs(out, exist_ok=True)
    for name, spec in FILES.items():
        spec["name"] = name
        if only is None or name in only:
            save_tga(fill(spec), os.path.join(out, name + ".tga"))
    for name, make in MASKS.items():
        if only is None or name in only:
            save_tga(make(), os.path.join(out, name + ".tga"))


if __name__ == "__main__":
    main(sys.argv)
