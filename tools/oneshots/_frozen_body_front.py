#!/usr/bin/env python3
"""One-shot: bake images2.0/units/FrozenBodyFront.png, the FRONT of the frozen
body's ice cube (the owner, 29 Nov 2026: the enemy sits in the middle of the
cube, and "it's fine if the black line covers a little bit").

The board draws a frozen body in three layers (BattlefieldView._frozen_node):
FrozenBody.png (Brotato's ice cube) behind, the enemy inside its front face, and
THIS in front — the same cube with the face's light glass turned see-through
(FACE_ALPHA) and everything else left solid. So the black outline round the face,
the top and the side are drawn OVER the enemy, and tuck its edges under the ice.

"Glass" is a pixel inside the face's box that is not the dark outline; the box is
BattlefieldView.FROZEN_FACE (x 20..75, y 36..98 of the 128 px cube), grown by the
outline's width so the anti-aliased rim goes see-through with it.

    python3 tools/oneshots/_frozen_body_front.py
"""

import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SRC = os.path.join(ROOT, "images2.0", "units", "FrozenBody.png")
OUT = os.path.join(ROOT, "images2.0", "units", "FrozenBodyFront.png")
FACE = (20, 36, 76, 99)     # x0, y0, x1, y1 (exclusive), in the 128 px cube
RIM = 2                     # the anti-aliased edge between the glass and the line
FACE_ALPHA = 0.4
DARK = 150                  # r+g+b under this is the black outline


def main():
    im = Image.open(SRC).convert("RGBA")
    px = im.load()
    x0, y0, x1, y1 = FACE
    for y in range(y0 - RIM, y1 + RIM):
        for x in range(x0 - RIM, x1 + RIM):
            r, g, b, a = px[x, y]
            if r + g + b >= DARK:
                px[x, y] = (r, g, b, int(a * FACE_ALPHA))
    im.save(OUT, optimize=True)
    print("wrote", os.path.relpath(OUT, ROOT))


if __name__ == "__main__":
    main()
