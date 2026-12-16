#!/usr/bin/env python3
"""Generate Flipic Lens macOS Finder per-format Document Type icons (.icns).

Style 1 (Modern macOS Bottom Color Band — Apple HIG + IINA aesthetic), sharing
the exact 9-color semantic palette with Flipic's in-app format corner badges.
Outputs into Resources/DocIcons/Doc-*.icns.
"""
import math
import os
import shutil
import subprocess
import tempfile
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "Resources", "DocIcons")
HN = "/System/Library/Fonts/HelveticaNeue.ttc"
PF = "/System/Library/AssetsV2/com_apple_MobileAsset_Font8/86ba2c91f017a3749571a82f2c6d890ac7ffb2fb.asset/AssetData/PingFang.ttc"

SPECS = [
    ("Doc-JPG",  "JPG",  (38, 108, 212), "photo"),
    ("Doc-PNG",  "PNG",  (24, 142, 92),  "png"),
    ("Doc-HEIC", "HEIC", (126, 76, 202), "heic"),
    ("Doc-RAW",  "RAW",  (204, 112, 12), "raw"),
    ("Doc-WEBP", "WEBP", (14, 138, 156), "webp"),
    ("Doc-AVIF", "AVIF", (18, 152, 142), "webp"),
    ("Doc-JXL",  "JXL",  (12, 116, 146), "webp"),
    ("Doc-PSD",  "PSD",  (38, 66, 172),  "psd"),
    ("Doc-GIF",  "GIF",  (206, 66, 108), "gif"),
    ("Doc-TIFF", "TIFF", (88, 98, 114),  "tiff"),
    ("Doc-BMP",  "BMP",  (75, 110, 140), "bmp"),
    ("Doc-JP2",  "JP2",  (61, 90, 153),  "photo"),
    ("Doc-TGA",  "TGA",  (91, 138, 60),  "bmp"),
    ("Doc-EXR",  "EXR",  (168, 114, 30), "hdr"),
    ("Doc-HDR",  "HDR",  (196, 99, 28),  "hdr"),
    ("Doc-ICNS", "ICNS", (154, 68, 158), "icns"),
    ("Doc-ICO",  "ICO",  (184, 86, 52),  "ico"),
    ("Doc-IMG",  "IMG",  (88, 98, 114),  "photo"),
]

ICONSET_ENTRIES = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
]


def hn_bold(size: int) -> ImageFont.FreeTypeFont:
    sz = max(6, int(size))
    try:
        return ImageFont.truetype(HN, sz, index=1)
    except Exception:
        return ImageFont.truetype(PF, sz, index=11)


def draw_motif(d: ImageDraw.ImageDraw, cx: float, cy: float, r: float, kind: str, rgb: tuple[int, int, int]):
    if r < 6:
        return
    tint = tuple(int(c * 0.42 + 125 * 0.58) for c in rgb)
    soft = tuple(int(c * 0.24 + 218 * 0.76) for c in rgb)
    sw = max(1, int(r * 0.09))

    if kind in ("photo", "heic"):
        x0, y0, x1, y1 = cx - r, cy - r * 0.72, cx + r, cy + r * 0.72
        d.rounded_rectangle((x0, y0, x1, y1), radius=max(2, int(r * 0.16)), fill=soft + (255,), outline=tint + (220,), width=sw)
        sr = max(1.5, r * 0.17)
        d.ellipse((x0 + r * 0.30 - sr, y0 + r * 0.34 - sr, x0 + r * 0.30 + sr, y0 + r * 0.34 + sr), fill=tint + (190,))
        pts1 = [(x0 + sw, y1 - sw), (x0 + r * 0.65, y0 + r * 0.62), (x0 + r * 1.15, y1 - sw)]
        pts2 = [(x0 + r * 0.72, y1 - sw), (x0 + r * 1.38, y0 + r * 0.42), (x1 - sw, y1 - sw)]
        d.polygon(pts1, fill=tint + (155,))
        d.polygon(pts2, fill=tint + (220,))
        if kind == "heic" and r >= 14:
            lx, ly = x1 - r * 0.32, y0 + r * 0.32
            d.ellipse((lx - r * 0.16, ly - r * 0.16, lx + r * 0.16, ly + r * 0.16), outline=tint + (210,), width=max(1, sw - 1))
            d.ellipse((lx - r * 0.06, ly - r * 0.06, lx + r * 0.06, ly + r * 0.06), fill=tint + (210,))

    elif kind == "png":
        x0, y0, x1, y1 = cx - r * 0.88, cy - r * 0.72, cx + r * 0.88, cy + r * 0.72
        d.rounded_rectangle((x0, y0, x1, y1), radius=max(2, int(r * 0.16)), fill=(252, 252, 252, 255), outline=tint + (220,), width=sw)
        cols, rows = 4, 3
        cw = (x1 - x0 - sw * 2) / cols
        ch = (y1 - y0 - sw * 2) / rows
        if cw > 1 and ch > 1:
            for rr in range(rows):
                for cc in range(cols):
                    if (rr + cc) % 2 == 0:
                        bx = x0 + sw + cc * cw
                        by = y0 + sw + rr * ch
                        d.rectangle((bx, by, bx + cw, by + ch), fill=tint + (115,))

    elif kind == "raw":
        d.ellipse((cx - r * 0.76, cy - r * 0.76, cx + r * 0.76, cy + r * 0.76), fill=soft + (255,), outline=tint + (235,), width=sw)
        d.ellipse((cx - r * 0.28, cy - r * 0.28, cx + r * 0.28, cy + r * 0.28), fill=(250, 248, 244, 255), outline=tint + (220,), width=max(1, sw - 1))
        for k in range(6):
            ang = math.radians(k * 60 + 15)
            ang2 = math.radians(k * 60 + 82)
            p1 = (cx + math.cos(ang) * r * 0.28, cy + math.sin(ang) * r * 0.28)
            p2 = (cx + math.cos(ang2) * r * 0.72, cy + math.sin(ang2) * r * 0.72)
            d.line([p1, p2], fill=tint + (200,), width=max(1, sw - 1))

    elif kind == "psd":
        for dy, alp in [(r * 0.34, 130), (0, 175), (-r * 0.34, 235)]:
            pts = [
                (cx, cy + dy - r * 0.32),
                (cx + r * 0.88, cy + dy),
                (cx, cy + dy + r * 0.32),
                (cx - r * 0.88, cy + dy),
            ]
            d.polygon(pts, fill=tint + (alp,))

    elif kind == "webp":
        rr = r * 0.74
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=soft + (255,), outline=tint + (225,), width=sw)
        d.ellipse((cx - rr * 0.45, cy - rr, cx + rr * 0.45, cy + rr), outline=tint + (190,), width=max(1, sw - 1))
        d.line([(cx - rr, cy), (cx + rr, cy)], fill=tint + (190,), width=max(1, sw - 1))
        d.line([(cx - rr * 0.82, cy - rr * 0.42), (cx + rr * 0.82, cy - rr * 0.42)], fill=tint + (160,), width=max(1, sw - 1))
        d.line([(cx - rr * 0.82, cy + rr * 0.42), (cx + rr * 0.82, cy + rr * 0.42)], fill=tint + (160,), width=max(1, sw - 1))

    elif kind == "gif":
        w0, h0 = r * 1.15, r * 0.86
        d.rounded_rectangle((cx - w0 * 0.72, cy - h0 * 0.68, cx + w0 * 0.32, cy + h0 * 0.36), radius=max(2, int(r * 0.14)), fill=soft + (240,), outline=tint + (160,), width=max(1, sw - 1))
        d.rounded_rectangle((cx - w0 * 0.36, cy - h0 * 0.36, cx + w0 * 0.72, cy + h0 * 0.68), radius=max(2, int(r * 0.14)), fill=soft + (255,), outline=tint + (235,), width=sw)
        px, py = cx + w0 * 0.18, cy + h0 * 0.16
        pr = r * 0.24
        d.polygon([(px - pr * 0.55, py - pr * 0.72), (px - pr * 0.55, py + pr * 0.72), (px + pr * 0.82, py)], fill=tint + (235,))

    elif kind == "tiff":
        x0, y0, x1, y1 = cx - r * 0.86, cy - r * 0.70, cx + r * 0.86, cy + r * 0.70
        d.rounded_rectangle((x0, y0, x1, y1), radius=max(2, int(r * 0.14)), fill=soft + (255,), outline=tint + (225,), width=sw)
        bars = [0.35, 0.72, 0.92, 0.58, 0.42]
        inner_w = (x1 - x0) - r * 0.44
        bw = inner_w / len(bars)
        pad_b = max(1.0, bw * 0.18)
        if bw - pad_b * 2 >= 1.0:
            for i, h_frac in enumerate(bars):
                bx = x0 + r * 0.22 + i * bw + pad_b
                bh = max(2.0, ((y1 - y0) - r * 0.40) * h_frac)
                d.rounded_rectangle((bx, y1 - r * 0.20 - bh, bx + bw - pad_b * 2, y1 - r * 0.20), radius=max(1, int(bw * 0.15)), fill=tint + (210,))

    elif kind == "icns":
        # macOS App Icon squircle silhouette with subtle 4-point icon sparkle
        s = r * 0.76
        d.rounded_rectangle((cx - s, cy - s, cx + s, cy + s), radius=max(3, int(s * 0.44)), fill=soft + (255,), outline=tint + (235,), width=sw)
        inner = s * 0.56
        d.rounded_rectangle((cx - inner, cy - inner, cx + inner, cy + inner), radius=max(2, int(inner * 0.36)), outline=tint + (135,), width=max(1, sw - 1))
        # Crisp 4-point star / app badge glyph in center
        st = s * 0.34
        k = st * 0.34
        pts = [
            (cx, cy - st), (cx + k, cy - k),
            (cx + st, cy), (cx + k, cy + k),
            (cx, cy + st), (cx - k, cy + k),
            (cx - st, cy), (cx - k, cy - k),
        ]
        d.polygon(pts, fill=tint + (235,))

    elif kind == "ico":
        # Multi-resolution icon container: 2x2 crisp rounded tiles (representing multi-size ICO set)
        s = r * 0.78
        gap = max(2.0, r * 0.14)
        tile = (s * 2 - gap) / 2.0
        rad_t = max(2, int(tile * 0.24))
        for rr in range(2):
            for cc in range(2):
                tx0 = cx - s + cc * (tile + gap)
                ty0 = cy - s + rr * (tile + gap)
                fill_c = tint + (225,) if (rr == 0 and cc == 0) else soft + (255,)
                d.rounded_rectangle((tx0, ty0, tx0 + tile, ty0 + tile), radius=rad_t, fill=fill_c, outline=tint + (225,), width=max(1, sw - 1))

    elif kind == "bmp":
        # Crisp bitmap pixel matrix (3x3 rounded pixels inside frame)
        x0, y0, x1, y1 = cx - r * 0.84, cy - r * 0.72, cx + r * 0.84, cy + r * 0.72
        d.rounded_rectangle((x0, y0, x1, y1), radius=max(2, int(r * 0.14)), fill=soft + (255,), outline=tint + (225,), width=sw)
        pad = r * 0.22
        gx0, gy0 = x0 + pad, y0 + pad * 0.85
        gw, gh = (x1 - x0) - pad * 2, (y1 - y0) - pad * 1.7
        cw, ch = gw / 3.0, gh / 3.0
        gap = max(1.5, r * 0.07)
        if cw - gap > 1 and ch - gap > 1:
            lit = {(0, 0), (0, 2), (1, 1), (2, 0), (2, 1)}
            for rr in range(3):
                for cc in range(3):
                    px0 = gx0 + cc * cw + gap / 2
                    py0 = gy0 + rr * ch + gap / 2
                    fc = tint + (220 if (rr, cc) in lit else 95,)
                    d.rounded_rectangle((px0, py0, px0 + cw - gap, py0 + ch - gap), radius=max(1, int(cw * 0.18)), fill=fc)

    elif kind == "hdr":
        # High dynamic range sun / radiance burst
        sr = r * 0.36
        d.ellipse((cx - sr, cy - sr, cx + sr, cy + sr), fill=tint + (225,))
        for k in range(8):
            ang = math.radians(k * 45)
            r1 = r * 0.50
            r2 = r * (0.82 if k % 2 == 0 else 0.70)
            p1 = (cx + math.cos(ang) * r1, cy + math.sin(ang) * r1)
            p2 = (cx + math.cos(ang) * r2, cy + math.sin(ang) * r2)
            d.line([p1, p2], fill=tint + (220,), width=max(2, sw))


def render_doc_icon(size: int, label: str, rgb: tuple[int, int, int], motif: str) -> Image.Image:
    S = 2 if size >= 64 else 4
    W = size * S
    H = size * S
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    pad_t = int(H * 0.055)
    pad_b = int(H * 0.075)
    page_w = int(W * 0.74)
    page_h = H - pad_t - pad_b
    px0 = (W - page_w) // 2
    py0 = pad_t
    px1 = px0 + page_w
    py1 = py0 + page_h
    fold = int(page_w * 0.26)
    rad = max(3, int(page_w * 0.09))

    # Ambient drop shadow (works in both Light and Dark Finder)
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    page_poly = [
        (px0 + rad, py0),
        (px1 - fold, py0),
        (px1, py0 + fold),
        (px1, py1 - rad),
        (px1 - rad, py1),
        (px0 + rad, py1),
        (px0, py1 - rad),
        (px0, py0 + rad),
    ]
    sd.polygon([(x, y + int(H * 0.025)) for x, y in page_poly], fill=(0, 0, 0, 74))
    im = Image.alpha_composite(im, sh.filter(ImageFilter.GaussianBlur(max(2, int(H * 0.028)))))

    # Warm print-paper document body
    page = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mask)
    md.rounded_rectangle((px0, py0, px1, py1), radius=rad, fill=255)
    md.polygon([(px1 - fold, py0 - 2), (px1 + 2, py0 - 2), (px1 + 2, py0 + fold)], fill=0)

    grad = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    gd = ImageDraw.Draw(grad)
    for y in range(py0, py1 + 1):
        t = (y - py0) / max(1, page_h)
        gd.line([(px0, y), (px1, y)], fill=(int(253 - t * 11), int(252 - t * 13), int(249 - t * 15), 255))
    page.paste(grad, (0, 0), mask)
    im = Image.alpha_composite(im, page)
    d = ImageDraw.Draw(im)

    # Subtle outer rim for crispness on pure white Finder backgrounds
    rim = (192, 190, 184, 215)
    lw = max(1, int(S * 0.7))
    d.line([(px0 + rad, py0), (px1 - fold, py0)], fill=rim, width=lw)
    d.line([(px0, py0 + rad), (px0, py1 - rad)], fill=rim, width=lw)
    d.line([(px1, py0 + fold), (px1, py1 - rad)], fill=rim, width=lw)
    d.line([(px0 + rad, py1), (px1 - rad, py1)], fill=rim, width=lw)

    # Dog-ear fold + underside shadow
    fsh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(fsh).polygon([
        (px1 - fold, py0),
        (px1 - fold - int(fold * 0.06), py0 + fold + int(fold * 0.14)),
        (px1, py0 + fold + int(fold * 0.08)),
    ], fill=(0, 0, 0, 40))
    im = Image.alpha_composite(im, fsh.filter(ImageFilter.GaussianBlur(max(2, int(H * 0.015)))))
    d = ImageDraw.Draw(im)
    flap = [
        (px1 - fold, py0),
        (px1 - fold, py0 + fold - int(rad * 0.45)),
        (px1 - fold + int(rad * 0.45), py0 + fold),
        (px1, py0 + fold),
    ]
    d.polygon(flap, fill=(236, 233, 227, 255), outline=(200, 197, 190, 230))

    # Motif (skip fine detail at 16px so color band stays dominant and crisp)
    if size >= 32:
        draw_motif(d, (px0 + px1) // 2, py0 + int(page_h * 0.40), int(page_w * 0.25), motif, rgb)

    # Signature bottom color band
    bx0 = px0 + int(page_w * (0.06 if size <= 32 else 0.08))
    bx1 = px1 - int(page_w * (0.06 if size <= 32 else 0.08))
    bh = int(page_h * (0.34 if size <= 16 else 0.28 if size <= 32 else 0.245))
    by1 = py1 - int(page_h * (0.06 if size <= 32 else 0.075))
    by0 = by1 - bh
    brad = max(3, int(bh * 0.24))

    b_ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(b_ov)
    bd.rounded_rectangle((bx0, by0, bx1, by1), radius=brad, fill=rgb + (255,))
    bd.rounded_rectangle((bx0 + 1, by0 + 1, bx1 - 1, by1 - 1), radius=max(2, brad - 1), outline=(255, 255, 255, 58), width=max(1, S // 2))

    # Draw bold text at >= 32px (at 16px, pure solid color bar reads cleaner than 4px mush)
    if size >= 32:
        fsize = int(bh * (0.64 if len(label) <= 3 else 0.53))
        f = hn_bold(fsize)
        bb = bd.textbbox((0, 0), label, font=f)
        tw, th = bb[2] - bb[0], bb[3] - bb[1]
        tx = (bx0 + bx1 - tw) / 2 - bb[0]
        ty = (by0 + by1 - th) / 2 - bb[1] - S * 0.35
        bd.text((tx, ty), label, font=f, fill=(255, 255, 255, 255))

    im = Image.alpha_composite(im, b_ov)
    return im.resize((size, size), Image.Resampling.LANCZOS)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    total_bytes = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, label, rgb, motif in SPECS:
            iconset = os.path.join(tmp, f"{name}.iconset")
            os.makedirs(iconset, exist_ok=True)
            cache = {}
            for fn, px in ICONSET_ENTRIES:
                if px not in cache:
                    cache[px] = render_doc_icon(px, label, rgb, motif)
                cache[px].save(os.path.join(iconset, fn), "PNG", optimize=True)
            out_icns = os.path.join(OUT_DIR, f"{name}.icns")
            subprocess.run(["iconutil", "-c", "icns", iconset, "-o", out_icns], check=True)
            sz = os.path.getsize(out_icns)
            total_bytes += sz
            print(f"  {name}.icns  ({sz / 1024:.1f} KB)")
    print(f"Total {len(SPECS)} .icns files: {total_bytes / 1024:.1f} KB ({total_bytes / 1024 / 1024:.2f} MB)")


if __name__ == "__main__":
    main()
