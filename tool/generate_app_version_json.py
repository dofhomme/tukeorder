#!/usr/bin/env python3
"""从 pubspec.yaml 生成 server/app_version.json（Android + Windows 字段齐全）。"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PUBSPEC = ROOT / "pubspec.yaml"
OUT = ROOT / "server" / "app_version.json"
RELEASE_OUT = ROOT / "release" / "version.json"

APK_URL = "https://api.imageok.cn/downloads/tukorder.apk"
WIN_URL = "https://api.imageok.cn/downloads/tukorder-setup.exe"


def parse_pubspec() -> tuple[str, int]:
    text = PUBSPEC.read_text(encoding="utf-8")
    m = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)", text, re.M)
    if not m:
        print("❌ pubspec.yaml 中找不到 version: X.Y.Z+N", file=sys.stderr)
        sys.exit(1)
    return m.group(1), int(m.group(2))


def load_existing_notes() -> tuple[str, bool]:
    if not OUT.exists():
        return "", False
    try:
        cfg = json.loads(OUT.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return "", False
    notes = (cfg.get("notes") or cfg.get("windowsReleaseNotes") or "").strip()
    force = bool(cfg.get("forceUpdate"))
    return notes, force


def main() -> None:
    version_name, build = parse_pubspec()
    notes, force = load_existing_notes()
    if not notes:
        notes = f"版本 V{version_name} (build {build}) 更新"

    payload = {
        "version": version_name,
        "build": build,
        "forceUpdate": force,
        "downloadUrl": APK_URL,
        "notes": notes,
        "windowsVersion": version_name,
        "windowsBuild": build,
        "windowsDownloadUrl": WIN_URL,
        "windowsReleaseNotes": notes,
    }

    OUT.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    OUT.write_text(text, encoding="utf-8")

    if "--release" in sys.argv:
        RELEASE_OUT.parent.mkdir(parents=True, exist_ok=True)
        RELEASE_OUT.write_text(text, encoding="utf-8")
        win_only = {
            "windowsVersion": version_name,
            "windowsBuild": build,
            "windowsDownloadUrl": WIN_URL,
            "windowsReleaseNotes": notes,
        }
        (ROOT / "release" / "windows_version.json").write_text(
            json.dumps(win_only, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )

    print(text)


if __name__ == "__main__":
    main()
