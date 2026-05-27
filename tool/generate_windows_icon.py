#!/usr/bin/env python3
"""生成 Windows 专用透明图标（不影响 Android）。

从带纯色底的 PNG 去除背景，输出：
  - assets/windows_app_icon.png（透明底）
  - windows/runner/resources/app_icon.ico（多尺寸，含 Alpha）
"""
from __future__ import annotations

import sys
from collections import deque
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SRC = ROOT / "assets" / "windows_app_icon_source.png"
OUT_PNG = ROOT / "assets" / "windows_app_icon.png"
OUT_ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"

ICO_SIZES = [(256, 256), (128, 128), (64, 64), (48, 48), (32, 32), (16, 16)]


def _color_dist(a: tuple[int, int, int], b: tuple[int, int, int]) -> int:
    return max(abs(a[0] - b[0]), abs(a[1] - b[1]), abs(a[2] - b[2]))


def flood_remove_background(img: Image.Image, tolerance: int = 28) -> Image.Image:
    """从四角泛洪，去掉与边角连通的纯色背景（黑/白底均可）。"""
    rgba = img.convert("RGBA")
    w, h = rgba.size
    px = rgba.load()
    corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
    seeds: list[tuple[int, int]] = []
    for x, y in corners:
        if px[x, y][3] > 0:
            seeds.append((x, y))
    if not seeds:
        return rgba

  # 以左上角颜色为「背景色」参考（四角应一致）
    bg = px[seeds[0][0], seeds[0][1]][:3]
    seen = set()
    q: deque[tuple[int, int]] = deque()

    for x, y in seeds:
        if (x, y) not in seen and _color_dist(px[x, y][:3], bg) <= tolerance:
            seen.add((x, y))
            q.append((x, y))

    while q:
        x, y = q.popleft()
        r, g, b, a = px[x, y]
        px[x, y] = (r, g, b, 0)
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in seen:
                if _color_dist(px[nx, ny][:3], bg) <= tolerance:
                    seen.add((nx, ny))
                    q.append((nx, ny))
    return rgba


def build_ico(png: Image.Image, dest: Path) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    icons: list[Image.Image] = []
    for size in ICO_SIZES:
        icons.append(png.resize(size, Image.Resampling.LANCZOS))
    icons[0].save(
        dest,
        format="ICO",
        sizes=[(i.width, i.height) for i in icons],
        append_images=icons[1:],
    )


def main() -> int:
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_SRC
    if not src.is_file():
        print(f"Source not found: {src}", file=sys.stderr)
        return 1

    raw = Image.open(src)
    transparent = flood_remove_background(raw)
    OUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    transparent.save(OUT_PNG, "PNG")
    build_ico(transparent, OUT_ICO)
    print(f"OK: {OUT_PNG}")
    print(f"OK: {OUT_ICO}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
