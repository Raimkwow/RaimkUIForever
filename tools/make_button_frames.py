"""Draws the action-button frames and their icon mask (media/button-*.tga).

    python3 make_button_frames.py <output folder>

128x128, 32-bit TGA. Each frame is a band that follows a rounded square, with a diagonal
sheen (bright at the top left, darker at the bottom right). 0.13.1: rounded
corners (radius 16 of 128, about as round as Retail's buttons) instead of the earlier 45-degree
cut; the band colours are the same as before, read once from those files (PROFILES).
The mask clips the square icon to the same outline, one pixel inside it.
"""
import math
import os
import sys

from PIL import Image

SIZE, RADIUS = 128, 16.0
# Colour and alpha per pixel of depth from the outer edge: (lit side, shaded side).
PROFILES = {
    "silver": {"lit": [(11, 11, 13, 255), (7, 7, 9, 255), (22, 22, 24, 255), (187, 187, 192, 255), (202, 202, 207, 255), (197, 197, 202, 255), (198, 198, 203, 255), (196, 196, 202, 255), (200, 200, 205, 255), (185, 185, 190, 254), (28, 28, 30, 255), (12, 12, 15, 238), (30, 30, 30, 17), (0, 0, 0, 0)],
        "shade": [(11, 11, 13, 255), (8, 8, 10, 255), (18, 18, 21, 255), (133, 133, 140, 255), (144, 144, 151, 255), (142, 142, 149, 255), (143, 143, 150, 255), (143, 143, 150, 255), (146, 146, 153, 255), (136, 136, 142, 254), (25, 25, 27, 255), (13, 13, 16, 238), (30, 30, 30, 17), (0, 0, 0, 0)]},
    "fine": {"lit": [(7, 7, 9, 255), (20, 20, 22, 255), (160, 160, 166, 255), (171, 171, 178, 255), (171, 171, 177, 254), (158, 158, 165, 255), (24, 24, 26, 238), (0, 0, 0, 17), (0, 0, 0, 0), (0, 0, 0, 1), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)],
        "shade": [(8, 8, 10, 255), (17, 17, 19, 255), (115, 115, 122, 255), (123, 123, 130, 255), (123, 123, 131, 254), (116, 116, 123, 255), (21, 21, 23, 238), (0, 0, 0, 17), (0, 0, 0, 0), (0, 0, 0, 1), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)]},
    "bronze": {"lit": [(15, 11, 6, 255), (11, 8, 4, 255), (26, 20, 12, 255), (188, 148, 90, 255), (203, 159, 98, 255), (198, 155, 96, 255), (199, 156, 95, 255), (197, 154, 95, 255), (201, 157, 97, 255), (185, 145, 89, 254), (32, 23, 14, 255), (17, 11, 6, 238), (30, 30, 15, 17), (0, 0, 0, 0)],
        "shade": [(15, 10, 6, 255), (12, 8, 5, 255), (23, 16, 9, 255), (138, 100, 55, 255), (150, 108, 60, 255), (147, 107, 59, 255), (148, 107, 60, 255), (148, 107, 60, 255), (151, 110, 61, 255), (141, 102, 57, 254), (29, 20, 12, 255), (17, 11, 7, 238), (30, 15, 15, 17), (0, 0, 0, 0)]},
    "bronzefine": {"lit": [(11, 8, 5, 255), (25, 18, 11, 255), (175, 135, 81, 255), (186, 144, 87, 255), (186, 144, 87, 254), (173, 134, 80, 255), (31, 22, 12, 238), (0, 0, 0, 17), (0, 0, 0, 0), (0, 0, 0, 1), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)],
        "shade": [(12, 8, 5, 255), (22, 15, 9, 255), (125, 89, 48, 255), (134, 95, 52, 255), (134, 96, 51, 254), (126, 90, 49, 255), (27, 19, 10, 238), (0, 0, 0, 17), (0, 0, 0, 0), (0, 0, 0, 1), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)]},
}


def depth(x, y, radius=RADIUS):
    """Distance inside the rounded square (negative outside) and the outward direction."""
    half = SIZE / 2.0
    px, py = x - half, y - half
    qx, qy = abs(px) - (half - radius), abs(py) - (half - radius)
    ox, oy = max(qx, 0.0), max(qy, 0.0)
    outside = math.hypot(ox, oy)
    d = radius - outside - min(max(qx, qy), 0.0)
    if qx > 0 and qy > 0:                                # corner: direction from its centre
        nx, ny = math.copysign(ox, px) / outside, math.copysign(oy, py) / outside
    elif qx > qy:
        nx, ny = math.copysign(1.0, px), 0.0
    else:
        nx, ny = 0.0, math.copysign(1.0, py)
    return d, nx, ny


def sample(profile, d):
    """Profile value at depth d: one value per pixel of depth, so straight edges stay as crisp
    as the original and only the corners are blended (by the supersampling in frame())."""
    return profile[min(int(d), len(profile) - 1)]


def sheen(x, y):
    """The metal's diagonal gradient, bright at the top left: measured on the earlier files
    (230 * (1 - 0.00208 * (x + y))), relative to the middle of the left edge where the
    profiles were read."""
    return (1.0 - 0.00208 * (x + y)) / (1.0 - 0.00208 * 69.0)


def frame(name, samples=4):
    profile = PROFILES[name]["lit"]
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            acc = [0.0, 0.0, 0.0, 0.0]
            shine = sheen(x + 0.5, y + 0.5)
            for i in range(samples):
                for j in range(samples):
                    d = depth(x + (i + 0.5) / samples, y + (j + 0.5) / samples)[0]
                    if d <= 0:
                        continue
                    value = sample(profile, d)
                    alpha = value[3] / 255.0
                    for c in range(3):
                        acc[c] += value[c] * shine * alpha
                    acc[3] += alpha
            n = float(samples * samples)
            if acc[3] > 0:
                px[x, y] = tuple(min(255, int(round(acc[c] / acc[3]))) for c in range(3)) + (int(round(255 * acc[3] / n)),)
    return img


def mask(samples=4):
    img = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            hit = 0
            for i in range(samples):
                for j in range(samples):
                    if depth(x + (i + 0.5) / samples, y + (j + 0.5) / samples)[0] >= 0.9:
                        hit += 1
            v = int(round(255.0 * hit / (samples * samples)))
            px[x, y] = (v, v, v, v)
    return img


def save_tga(img, path):
    img.save(path, format="TGA", compression=None)


def main(argv):
    out = argv[1]
    os.makedirs(out, exist_ok=True)
    for name in PROFILES:
        save_tga(frame(name), os.path.join(out, "button-%s.tga" % name))
    save_tga(mask(), os.path.join(out, "button-mask.tga"))


if __name__ == "__main__":
    main(sys.argv)
