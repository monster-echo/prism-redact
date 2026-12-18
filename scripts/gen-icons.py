#!/usr/bin/env python3
"""Generate unified App Logo assets for Prism Redact (棱镜密扫).

Palette (aligned with AppTheme / SPEC §5.1 & §5.3):
  - Deep Trust Indigo: #1D4ED8
  - Prism Teal:        #0F766E
  - Teal Highlight:    #2DD4BF
  - Vault Obsidian:    #0F172A
  - Pure White:        #FFFFFF

Outputs:
  - design/app_icon_512.png (512x512 store icon)
  - AppScope/resources/base/media/{foreground.png, background.png, layered_image.json}
  - entry/src/main/resources/base/media/{foreground.png, background.png, layered_image.json} (byte-identical)
  - entry/src/main/resources/base/media/startIcon.png (256x256 rounded)
  - entry/src/main/resources/base/media/ic_brand_prism.png (192x192 rounded)
"""
from __future__ import annotations

import json
import math
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_MEDIA = os.path.join(ROOT, "AppScope", "resources", "base", "media")
ENTRY_MEDIA = os.path.join(ROOT, "entry", "src", "main", "resources", "base", "media")
DESIGN_DIR = os.path.join(ROOT, "design")

HI = 2048
OUT = 1024
FG_SAFE_OUT = 860
RADIUS_RATIO = 13 / 44

C_INDIGO = (29, 78, 216)      # #1D4ED8
C_INDIGO_MID = (20, 52, 146)
C_OBSIDIAN = (15, 23, 42)     # #0F172A
C_TEAL = (15, 118, 110)       # #0F766E
C_TEAL_BRIGHT = (45, 212, 191)  # #2DD4BF
C_WHITE = (255, 255, 255)     # #FFFFFF
C_SLATE_LINE = (203, 213, 225)


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def lerp_rgb(c1: tuple[int, int, int], c2: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    t = max(0.0, min(1.0, t))
    return (
        int(round(lerp(c1[0], c2[0], t))),
        int(round(lerp(c1[1], c2[1], t))),
        int(round(lerp(c1[2], c2[2], t))),
    )


def build_background(size: int) -> Image.Image:
    """Create a rich indigo-to-obsidian diagonal gradient with subtle prism glow."""
    bg = Image.new("RGB", (size, size), C_OBSIDIAN)
    px = bg.load()
    cx, cy = size * 0.28, size * 0.22
    max_d = math.hypot(size, size)
    for y in range(size):
        fy = y / (size - 1)
        for x in range(size):
            fx = x / (size - 1)
            diag = 0.58 * fx + 0.42 * fy
            base = lerp_rgb(C_INDIGO, C_OBSIDIAN, diag ** 0.92)
            # Subtle radial indigo-teal aura near top-left prism apex
            dist = math.hypot(x - cx, y - cy) / (max_d * 0.55)
            glow = max(0.0, 1.0 - dist) ** 2.2
            c = lerp_rgb(base, (37, 99, 235), glow * 0.35)
            px[x, y] = c

    # Subtle diagonal refraction band across background
    overlay = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)
    draw.polygon(
        [
            (int(size * 0.45), 0),
            (size, 0),
            (size, int(size * 0.48)),
            (int(size * 0.20), size),
            (0, size),
            (0, int(size * 0.65)),
        ],
        fill=(45, 212, 191, 16),
    )
    draw.polygon(
        [
            (int(size * 0.58), 0),
            (size, 0),
            (size, int(size * 0.32)),
            (int(size * 0.42), size),
            (int(size * 0.22), size),
        ],
        fill=(255, 255, 255, 10),
    )
    composed = bg.convert("RGBA")
    composed.alpha_composite(overlay)
    return composed.convert("RGB")


def draw_foreground_hires() -> Image.Image:
    """Draw the prism refraction shield + physical redaction bar at 2048x2048."""
    canvas = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    cx = HI // 2
    cy = HI // 2

    # Shield geometry (centered, occupies ~1560x1680 inside 2048)
    top_y = 220
    shoulder_y = 430
    mid_y = 1120
    bottom_y = 1835
    half_w = 640

    shield_pts = [
        (cx, top_y),
        (cx + half_w, shoulder_y),
        (cx + half_w - 30, mid_y),
        (cx, bottom_y),
        (cx - half_w + 30, mid_y),
        (cx - half_w, shoulder_y),
    ]

    left_facet = [
        (cx, top_y),
        (cx, bottom_y),
        (cx - half_w + 30, mid_y),
        (cx - half_w, shoulder_y),
    ]
    right_facet = [
        (cx, top_y),
        (cx + half_w, shoulder_y),
        (cx + half_w - 30, mid_y),
        (cx, bottom_y),
    ]
    top_prism = [
        (cx, top_y + 72),
        (cx + 390, shoulder_y + 52),
        (cx, 720),
        (cx - 390, shoulder_y + 52),
    ]

    # Soft drop shadow
    shadow = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    s_draw = ImageDraw.Draw(shadow)
    s_pts = [(x, y + 34) for (x, y) in shield_pts]
    s_draw.polygon(s_pts, fill=(6, 10, 22, 145))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=38))
    canvas.alpha_composite(shadow)

    # Outer shield crisp border glow
    shield_layer = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    d = ImageDraw.Draw(shield_layer)
    d.polygon(left_facet, fill=C_WHITE)
    d.polygon(right_facet, fill=C_TEAL)

    # Diagonal refraction facet on right side
    refract_band = [
        (cx, top_y),
        (cx + half_w, shoulder_y),
        (cx + half_w - 14, 790),
        (cx, 1040),
    ]
    d.polygon(refract_band, fill=(19, 145, 134))

    # Top prism diamond highlight
    d.polygon(top_prism, fill=(238, 246, 255, 240))
    d.polygon(
        [
            (cx, top_y + 72),
            (cx + 390, shoulder_y + 52),
            (cx, 720),
        ],
        fill=C_TEAL_BRIGHT,
    )

    # Subtle inner shield outline for clean edge separation
    d.line(shield_pts + [shield_pts[0]], fill=(255, 255, 255, 220), width=18, joint="curve")

    # Document text lines inside left & right shield areas (above & below redaction bar)
    # Above bar
    d.rounded_rectangle((cx - 430, 775, cx - 75, 815), radius=20, fill=C_SLATE_LINE)
    d.rounded_rectangle((cx + 75, 775, cx + 410, 815), radius=20, fill=(153, 246, 228, 175))
    # Below bar
    d.rounded_rectangle((cx - 380, 1230, cx - 75, 1270), radius=20, fill=C_SLATE_LINE)
    d.rounded_rectangle((cx + 75, 1230, cx + 350, 1270), radius=20, fill=(153, 246, 228, 175))
    d.rounded_rectangle((cx - 260, 1335, cx - 75, 1375), radius=20, fill=C_SLATE_LINE)
    d.rounded_rectangle((cx + 75, 1335, cx + 250, 1375), radius=20, fill=(153, 246, 228, 150))

    canvas.alpha_composite(shield_layer)

    # Physical Redaction Obsidian Bar across center of shield
    bar_x0, bar_y0 = cx - 760, 905
    bar_x1, bar_y1 = cx + 760, 1145

    bar_shadow = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    bs_draw = ImageDraw.Draw(bar_shadow)
    bs_draw.rounded_rectangle((bar_x0, bar_y0 + 18, bar_x1, bar_y1 + 18), radius=48, fill=(5, 8, 18, 165))
    bar_shadow = bar_shadow.filter(ImageFilter.GaussianBlur(radius=24))
    canvas.alpha_composite(bar_shadow)

    bar_layer = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    bd = ImageDraw.Draw(bar_layer)
    bd.rounded_rectangle((bar_x0, bar_y0, bar_x1, bar_y1), radius=48, fill=C_OBSIDIAN)
    # Crisp teal scan accent border & laser scan line
    bd.rounded_rectangle((bar_x0, bar_y0, bar_x1, bar_y1), radius=48, outline=C_TEAL_BRIGHT, width=14)

    # Minimal geometric redaction mask blocks & lock notch inside obsidian bar
    bd.rounded_rectangle((cx - 610, 985, cx - 190, 1065), radius=22, fill=C_WHITE)
    bd.rounded_rectangle((cx - 130, 985, cx + 190, 1065), radius=22, fill=C_TEAL_BRIGHT)
    # Physical shield checkmark / seal emblem on right end of obsidian bar
    seal_cx, seal_cy = cx + 470, 1025
    bd.ellipse((seal_cx - 62, seal_cy - 62, seal_cx + 62, seal_cy + 62), fill=C_TEAL)
    bd.line(
        [(seal_cx - 26, seal_cy + 2), (seal_cx - 4, seal_cy + 24), (seal_cx + 30, seal_cy - 20)],
        fill=C_WHITE,
        width=18,
        joint="curve",
    )
    canvas.alpha_composite(bar_layer)

    # L-shaped optical scanner corner brackets around the prism shield
    bracket_layer = Image.new("RGBA", (HI, HI), (0, 0, 0, 0))
    kd = ImageDraw.Draw(bracket_layer)
    b_arm = 130
    b_thick = 26
    pad_x, pad_y = 240, 210
    corners = [
        # top-left
        ([(pad_x, pad_y + b_arm), (pad_x, pad_y), (pad_x + b_arm, pad_y)]),
        # top-right
        ([(HI - pad_x - b_arm, pad_y), (HI - pad_x, pad_y), (HI - pad_x, pad_y + b_arm)]),
        # bottom-left
        ([(pad_x, HI - pad_y - b_arm), (pad_x, HI - pad_y), (pad_x + b_arm, HI - pad_y)]),
        # bottom-right
        ([(HI - pad_x - b_arm, HI - pad_y), (HI - pad_x, HI - pad_y), (HI - pad_x, HI - pad_y - b_arm)]),
    ]
    for pts in corners:
        kd.line(pts, fill=(45, 212, 191, 225), width=b_thick, joint="curve")
    canvas.alpha_composite(bracket_layer)

    return canvas


def rounded(im: Image.Image, size: int) -> Image.Image:
    out = im.resize((size, size), Image.LANCZOS).convert("RGBA")
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=int(size * RADIUS_RATIO), fill=255
    )
    out.putalpha(mask)
    return out


def main() -> None:
    os.makedirs(APP_MEDIA, exist_ok=True)
    os.makedirs(ENTRY_MEDIA, exist_ok=True)
    os.makedirs(DESIGN_DIR, exist_ok=True)

    bg_hi = build_background(HI)
    fg_hi = draw_foreground_hires()

    # Downsample background to 1024x1024
    bg_1024 = bg_hi.resize((OUT, OUT), Image.LANCZOS)

    # Downsample foreground into 860x860 safe box centered on 1024x1024 transparent canvas
    fg_safe = fg_hi.resize((FG_SAFE_OUT, FG_SAFE_OUT), Image.LANCZOS)
    fg_1024 = Image.new("RGBA", (OUT, OUT), (0, 0, 0, 0))
    offset = (OUT - FG_SAFE_OUT) // 2
    fg_1024.alpha_composite(fg_safe, (offset, offset))

    layered_json = json.dumps(
        {
            "layered-image": {
                "background": "$media:background",
                "foreground": "$media:foreground",
            }
        },
        indent=2,
    ) + "\n"

    for folder in (APP_MEDIA, ENTRY_MEDIA):
        bg_1024.save(os.path.join(folder, "background.png"), format="PNG", optimize=True)
        fg_1024.save(os.path.join(folder, "foreground.png"), format="PNG", optimize=True)
        with open(os.path.join(folder, "layered_image.json"), "w", encoding="utf-8") as f:
            f.write(layered_json)

    # Compose full icon at 1024x1024 for store, startIcon, and brand icon
    composed = bg_1024.convert("RGBA")
    composed.alpha_composite(fg_1024)

    store_512 = composed.resize((512, 512), Image.LANCZOS).convert("RGB")
    store_512.save(os.path.join(DESIGN_DIR, "app_icon_512.png"), format="PNG", optimize=True)

    rounded(composed, 256).save(os.path.join(ENTRY_MEDIA, "startIcon.png"), format="PNG", optimize=True)
    rounded(composed, 192).save(os.path.join(ENTRY_MEDIA, "ic_brand_prism.png"), format="PNG", optimize=True)

    print("Generated all Prism Redact logo assets cleanly.")


if __name__ == "__main__":
    main()
