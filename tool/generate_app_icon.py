#!/usr/bin/env python3
"""从 assets/icon/app_icon.png 生成 Android / Windows / Web 启动图标。"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "assets" / "icon" / "app_icon.png"
RES = ROOT / "android" / "app" / "src" / "main" / "res"
WIN_ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
WEB_ICONS = ROOT / "web" / "icons"

# 标准 launcher 尺寸（px）
MIPMAP = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}

# adaptive icon 前景层（px，含安全边距）
ADAPTIVE = {
    "drawable-mdpi": 108,
    "drawable-hdpi": 162,
    "drawable-xhdpi": 216,
    "drawable-xxhdpi": 324,
    "drawable-xxxhdpi": 432,
}


def resize_square(img: Image.Image, size: int) -> Image.Image:
    return img.resize((size, size), Image.Resampling.LANCZOS)


def load_square_src() -> Image.Image:
    if not SRC.exists():
        raise SystemExit(f"源图不存在: {SRC}")
    img = Image.open(SRC).convert("RGBA")
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    return img.crop((left, top, left + side, top + side))


def write_windows_ico(img: Image.Image) -> None:
    WIN_ICO.parent.mkdir(parents=True, exist_ok=True)
    sizes = [(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]
    img.save(WIN_ICO, format="ICO", sizes=sizes)
    print(f"  {WIN_ICO.relative_to(ROOT)}")


def write_web_icons(img: Image.Image) -> None:
    WEB_ICONS.mkdir(parents=True, exist_ok=True)
    for name, px in [
        ("Icon-192.png", 192),
        ("Icon-512.png", 512),
        ("Icon-maskable-192.png", 192),
        ("Icon-maskable-512.png", 512),
    ]:
        out = WEB_ICONS / name
        resize_square(img, px).save(out)
        print(f"  web/icons/{name} ({px}px)")
    favicon = ROOT / "web" / "favicon.png"
    resize_square(img, 32).save(favicon)
    print(f"  web/favicon.png")


def main() -> None:
    img = load_square_src()
    write_windows_ico(img)
    write_web_icons(img)

    for folder, px in MIPMAP.items():
        out_dir = RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        icon = resize_square(img, px)
        icon.save(out_dir / "ic_launcher.png")
        icon.save(out_dir / "ic_launcher_round.png")
        print(f"  {folder}/ic_launcher.png ({px}px)")

    for folder, px in ADAPTIVE.items():
        out_dir = RES / folder
        out_dir.mkdir(parents=True, exist_ok=True)
        fg = resize_square(img, px)
        fg.save(out_dir / "ic_launcher_foreground.png")
        print(f"  {folder}/ic_launcher_foreground.png ({px}px)")

    # 自适应图标 XML（Android 8+）
    anydpi = RES / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@drawable/ic_launcher_foreground"/>
</adaptive-icon>
"""
    (anydpi / "ic_launcher.xml").write_text(xml, encoding="utf-8")
    (anydpi / "ic_launcher_round.xml").write_text(xml, encoding="utf-8")

    values = RES / "values"
    values.mkdir(parents=True, exist_ok=True)
    colors_path = values / "colors.xml"
    colors_content = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#FFFFFF</color>
</resources>
"""
    colors_path.write_text(colors_content, encoding="utf-8")
    print("  mipmap-anydpi-v26 + values/colors.xml (background #FFFFFF)")
    print("Done.")


if __name__ == "__main__":
    main()
