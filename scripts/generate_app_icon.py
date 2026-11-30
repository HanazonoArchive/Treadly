"""Generates the white/orange Poppins Treadly app icon and Android mipmaps."""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
FONT_PATH = ROOT / "assets" / "fonts" / "Poppins-Medium.ttf"
RES_DIR = ROOT / "android" / "app" / "src" / "main" / "res"
ASSETS_IMG_DIR = ROOT / "assets" / "images"

WORDMARK = "TREADLY"
ORANGE_RGBA = (234, 88, 12, 255)   # AppTheme.accentOrange = #EA580C
WHITE_RGBA = (255, 255, 255, 255)
CLEAR_RGBA = (255, 255, 255, 0)

LEGACY_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

ADAPTIVE_FOREGROUND_SIZES = {
    "mipmap-mdpi": 108,
    "mipmap-hdpi": 162,
    "mipmap-xhdpi": 216,
    "mipmap-xxhdpi": 324,
    "mipmap-xxxhdpi": 432,
}


def render_wordmark(canvas_px: int, target_width_ratio: float, bg_rgba: tuple[int, int, int, int]) -> Image.Image:
    """Renders WORDMARK centered by ink bounding box using 4x supersampling."""
    scale = 4
    hi_size = canvas_px * scale
    target_w = hi_size * target_width_ratio
    # Match HomeHeader's subtle letterSpacing relative to font size (~0.5 / 28 = 1.8%)
    tracking_ratio = 0.018

    def measure_with_tracking(font_px: int):
        font = ImageFont.truetype(str(FONT_PATH), font_px)
        tracking = font_px * tracking_ratio
        dummy = ImageDraw.Draw(Image.new("RGBA", (1, 1), CLEAR_RGBA))
        advances = [dummy.textlength(ch, font=font) for ch in WORDMARK]
        total_advance = sum(advances) + tracking * (len(WORDMARK) - 1)
        return font, tracking, advances, total_advance

    # Binary search the exact font size whose tracked width matches target_w
    lo, hi = 10, hi_size
    best = measure_with_tracking(lo)
    while lo <= hi:
        mid = (lo + hi) // 2
        res = measure_with_tracking(mid)
        if res[3] <= target_w:
            best = res
            lo = mid + 1
        else:
            hi = mid - 1

    font, tracking, advances, total_advance = best
    # Render onto oversized transparent layer first, then crop exact ink bbox so centering is optical
    tmp = Image.new("RGBA", (hi_size, hi_size), CLEAR_RGBA)
    draw = ImageDraw.Draw(tmp)
    x = (hi_size - total_advance) / 2.0
    y = hi_size / 2.0
    for ch, adv in zip(WORDMARK, advances):
        draw.text((x, y), ch, font=font, fill=ORANGE_RGBA, anchor="lm")
        x += adv + tracking

    bbox = tmp.getbbox()
    assert bbox is not None, "Rendered wordmark bounding box is empty"
    ink = tmp.crop(bbox)

    out_hi = Image.new("RGBA", (hi_size, hi_size), bg_rgba)
    paste_x = (hi_size - ink.width) // 2
    paste_y = (hi_size - ink.height) // 2
    out_hi.alpha_composite(ink, (paste_x, paste_y))

    return out_hi.resize((canvas_px, canvas_px), Image.Resampling.LANCZOS)


def main():
    assert FONT_PATH.exists(), f"Missing font file: {FONT_PATH}"
    ASSETS_IMG_DIR.mkdir(parents=True, exist_ok=True)

    # 1. Master full-bleed white icon (for legacy & preview) and adaptive foreground
    master_full = render_wordmark(1024, target_width_ratio=0.80, bg_rgba=WHITE_RGBA)
    master_full_path = ASSETS_IMG_DIR / "app_icon.png"
    master_full.convert("RGB").save(master_full_path, "PNG", optimize=True)
    print(f"Saved master full icon: {master_full_path} ({master_full.size})")

    master_fg = render_wordmark(1024, target_width_ratio=0.59, bg_rgba=CLEAR_RGBA)
    master_fg_path = ASSETS_IMG_DIR / "app_icon_foreground.png"
    master_fg.save(master_fg_path, "PNG", optimize=True)
    print(f"Saved master adaptive foreground: {master_fg_path} ({master_fg.size})")

    # 2. Legacy mipmap icons (solid white RGB PNG)
    for folder, px in LEGACY_SIZES.items():
        dest_dir = RES_DIR / folder
        dest_dir.mkdir(parents=True, exist_ok=True)
        out = master_full.resize((px, px), Image.Resampling.LANCZOS).convert("RGB")
        out_path = dest_dir / "ic_launcher.png"
        out.save(out_path, "PNG", optimize=True)
        print(f"Saved {out_path} ({px}x{px})")

    # 3. Android 8+ Adaptive Icon foregrounds (transparent RGBA PNG)
    for folder, px in ADAPTIVE_FOREGROUND_SIZES.items():
        dest_dir = RES_DIR / folder
        dest_dir.mkdir(parents=True, exist_ok=True)
        out = master_fg.resize((px, px), Image.Resampling.LANCZOS)
        out_path = dest_dir / "ic_launcher_foreground.png"
        out.save(out_path, "PNG", optimize=True)
        print(f"Saved {out_path} ({px}x{px})")


if __name__ == "__main__":
    main()
