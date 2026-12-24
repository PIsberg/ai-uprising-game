#!/usr/bin/env python3
"""Ink a render into a comic panel, or two renders of one shot joined down a torn middle line.

    python tools/comic_ink.py <render.png> <out.png>
    python tools/comic_ink.py <left.png> <right.png> <out.png>

Built for the Restore Point 03:13 briefing panel (tools/restore_panel.tscn renders the
halves); one picture is enough for the rest (tools/airgap_panel.tscn). Needs Pillow and NumPy. Same frame as the drawn panels in assets/comics:
1024x1024, a rough black border on a paper margin.
"""
import sys

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter, ImageOps

SIZE = 1024


def ink(path):
    im = Image.open(path).convert("RGB")
    s = min(im.size)
    im = im.crop(((im.width - s) // 2, (im.height - s) // 2, (im.width + s) // 2, (im.height + s) // 2))
    im = im.resize((SIZE, SIZE), Image.LANCZOS)
    im = ImageOps.autocontrast(im, cutoff=1, preserve_tone=True)
    im = im.point([int(255 * (v / 255) ** 0.72) for v in range(256)] * 3)  # posterizing eats the darks
    flat = im.filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.SMOOTH_MORE)
    flat = ImageEnhance.Color(ImageOps.posterize(flat, 4)).enhance(1.35)
    grey = np.asarray(im.convert("L").filter(ImageFilter.GaussianBlur(1.2)), dtype=np.float32)
    wide = np.asarray(im.convert("L").filter(ImageFilter.GaussianBlur(3.4)), dtype=np.float32)
    # Difference of Gaussians: a dark line where a surface turns away from the light.
    line = np.clip(1.0 - np.clip((wide - grey) - 2.2, 0, None) / 6.0, 0, 1)
    # Hatching in the deep shadows only.
    y, x = np.mgrid[0:SIZE, 0:SIZE]
    hatch = ((x + y) % 7 < 2) & (wide < 62) & (wide > 20)
    line[hatch] *= 0.45
    out = np.asarray(flat, dtype=np.float32) * line[..., None]
    return Image.fromarray(out.astype("uint8"))


def torn(a, b, rng):
    pts, yy = [], 0
    while yy < SIZE + 40:
        pts.append((SIZE / 2 + 34 * (1 if len(pts) % 2 else -1) * rng.uniform(0.35, 1.0) + (SIZE / 2 - yy) * 0.12, yy))
        yy += rng.integers(34, 88)
    mask = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(mask).polygon([(0, 0), *pts, (0, SIZE)], fill=255)
    im = Image.composite(a, b, mask)
    d = ImageDraw.Draw(im)
    d.line(pts, fill=(8, 10, 14), width=17, joint="curve")
    d.line(pts, fill=(215, 250, 255), width=7, joint="curve")
    return im


def main():
    *src, dst = sys.argv[1:]
    if len(src) not in (1, 2):
        sys.exit(__doc__)
    rng = np.random.default_rng(313)
    im = ink(src[0]) if len(src) == 1 else torn(ink(src[0]), ink(src[1]), rng)
    # Paper margin and a hand-inked frame.
    paper = Image.new("RGB", (SIZE, SIZE), (206, 206, 202))
    noise = Image.fromarray(rng.integers(226, 256, (SIZE, SIZE), dtype="uint8"))
    paper = ImageChops.multiply(paper, Image.merge("RGB", (noise,) * 3))
    frame = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(frame).rounded_rectangle((16, 16, SIZE - 16, SIZE - 16), 10, fill=255)
    paper.paste(im, (0, 0), frame)
    d = ImageDraw.Draw(paper)
    for _ in range(5):
        j = [int(v) for v in rng.integers(-3, 4, 4)]
        d.rounded_rectangle((16 + j[0], 16 + j[1], SIZE - 16 + j[2], SIZE - 16 + j[3]), 10, outline=(6, 6, 8), width=4)
    paper.save(dst, optimize=True)
    print(dst, paper.size)


if __name__ == "__main__":
    main()
