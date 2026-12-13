#!/usr/bin/env python3
"""TapRoom app icon, v1.0.2: restyled to match BrewStore's icon
under one shared spec based on the iOS 17 App Store icon —
full-bleed diagonal gradient (lighter top-left, deeper
bottom-right), one flat pure-white symbol centered, no inset
outline ring, no drop shadow, no extra decoration. (This
replaces the v1.0.1 style: vertical gradient + white inset
outline + black corners; iOS applies the squircle mask, so the
artwork is a full-bleed square.)

TapRoom's version: amber #FF9500 top-left -> deep copper
#B05410 bottom-right, with TapRoom's own tap/faucet + droplet
symbol. BrewStore's is the same treatment in orange-red with a
mug. Only the style/gradient treatment follows the App Store
icon — no Apple glyph or artwork is copied.
Drawn programmatically — no copyrighted artwork.
Output: Icon.png (1024x1024) next to this script.
"""
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFont

S = 1024
SS = 4                      # supersample factor for smooth edges
AMBER = (255, 149, 0)       # #FF9500, top-left
COPPER = (176, 84, 16)      # #B05410, bottom-right (deep copper)
WHITE = (255, 255, 255)
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

# Negative-space "T" cut into the riser. Kept only if it stays
# crisp at home-screen size; see BUILD-NOTES v1.0.2.
WITH_T = True


def diagonal_gradient(size, top_left, bottom_right):
    """Full-bleed diagonal gradient, top-left -> bottom-right."""
    axis = np.arange(size, dtype=np.float32)
    t = (axis[None, :] + axis[:, None]) / (2.0 * (size - 1))
    start = np.array(top_left, dtype=np.float32)
    end = np.array(bottom_right, dtype=np.float32)
    rgb = start + (end - start) * t[:, :, None]
    return Image.fromarray(np.rint(rgb).astype(np.uint8), "RGB")


def render(with_t=WITH_T):
    n = S * SS
    gradient = diagonal_gradient(n, AMBER, COPPER)
    img = gradient.copy()
    draw = ImageDraw.Draw(img)

    def rounded(box, radius, fill=WHITE):
        draw.rounded_rectangle([c * SS for c in box],
                               radius=radius * SS, fill=fill)

    def ellipse(box, fill=WHITE):
        draw.ellipse([c * SS for c in box], fill=fill)

    # Tap/faucet, flat white, bold, centered with App Store-like
    # margins (glyph spans ~61% of the width). Geometry carried
    # over from v1.0.1, nudged down 19px to center it vertically
    # now that the inset outline is gone.
    dy = 19
    rounded([250, 168 + dy, 660, 244 + dy], 38)   # cross handle
    ellipse([202, 158 + dy, 298, 254 + dy])       # handle knobs
    ellipse([612, 158 + dy, 708, 254 + dy])
    rounded([415, 232 + dy, 475, 336 + dy], 20)   # handle stem
    rounded([330, 320 + dy, 500, 760 + dy], 44)   # riser (holds the T)
    rounded([330, 320 + dy, 800, 480 + dy], 48)   # barrel
    rounded([690, 320 + dy, 800, 590 + dy], 44)   # spout
    rounded([664, 540 + dy, 826, 622 + dy], 34)   # nozzle flare
    rounded([252, 736 + dy, 578, 812 + dy], 38)   # base flange

    # Droplet below the spout, white like the rest of the glyph.
    cx, top = 745, 652 + dy
    draw.polygon([(cx - 46) * SS, (top + 96) * SS,
                  (cx + 46) * SS, (top + 96) * SS,
                  cx * SS, top * SS], fill=WHITE)
    ellipse([cx - 48, top + 64, cx + 48, top + 176])

    if with_t:
        # Negative-space "T" in the riser, filled with the
        # background gradient — the same trick as BrewStore's
        # "B" in the mug.
        letter = Image.new("L", (n, n), 0)
        ldraw = ImageDraw.Draw(letter)
        font = ImageFont.truetype(FONT, 228 * SS)
        ldraw.text((415 * SS, (612 + dy) * SS), "T", font=font,
                   fill=255, anchor="mm")
        img.paste(gradient, (0, 0), letter)

    return img.resize((S, S), Image.LANCZOS)


def main():
    img = render()
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "Icon.png")
    img.save(out)
    print("wrote", out, img.size, "with_t =", WITH_T)


if __name__ == "__main__":
    main()
