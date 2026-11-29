#!/usr/bin/env python3
"""One-shot: draw the Frozen Body unit's picture (Freeze, the owner, 29 Nov 2026).

(Freeze's own status icon is ❄, drawn with the rest by
tools/build_status_art.py.)

    images2.0/units/FrozenBody.png   the Frozen Body unit's picture — a pale ice
                                     block. The board draws a frozen body as the
                                     ENEMY's own picture under a wash of this
                                     (BattlefieldView._frozen_node); the picture
                                     on its own is what the Collection and a hover
                                     card show.

Drawn at 4x and shrunk with Lanczos, so the strokes are anti-aliased.

    python3 tools/oneshots/_freeze_art.py
"""

import os

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SS = 4


def _line(d, a, b, w, colour):
    d.line([a, b], fill=colour, width=w)
    r = w / 2
    for (x, y) in (a, b):
        d.ellipse([x - r, y - r, x + r, y + r], fill=colour)


def ice_block(size=100):
    big = size * SS
    im = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    m = int(big * 0.06)
    r = int(big * 0.12)
    d.rounded_rectangle([m, m, big - m, big - m], radius=r,
                        fill=(170, 220, 255, 150), outline=(235, 248, 255, 255),
                        width=int(big * 0.05))
    # the shine: two diagonal streaks across the upper left
    hi = (255, 255, 255, 200)
    _line(d, (big * 0.24, big * 0.46), (big * 0.46, big * 0.24), int(big * 0.05), hi)
    _line(d, (big * 0.26, big * 0.64), (big * 0.64, big * 0.26), int(big * 0.03), hi)
    # a crack low on the right
    crack = (225, 245, 255, 230)
    pts = [(big * 0.62, big * 0.94), (big * 0.70, big * 0.76),
           (big * 0.64, big * 0.66), (big * 0.78, big * 0.54)]
    for a, b in zip(pts, pts[1:]):
        _line(d, a, b, int(big * 0.025), crack)
    return im.resize((size, size), Image.LANCZOS)


def main():
    out = os.path.join(ROOT, "images2.0", "units", "FrozenBody.png")
    ice_block().save(out)
    print("wrote", os.path.relpath(out, ROOT))


if __name__ == "__main__":
    main()
