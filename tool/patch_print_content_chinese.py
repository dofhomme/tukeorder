#!/usr/bin/env python3
"""修补 bluetooth_print_v2 PrintContent：中文热敏打印开启 Kanji 模式。"""
from __future__ import annotations

import sys
from pathlib import Path

MARKER = "PATCH_TUKORDER_CHINESE"

OLD = """                        if(fontZoom>1){
                              esc.addSetKanjiFontMode(EscCommand.ENABLE.ON, EscCommand.ENABLE.ON, EscCommand.ENABLE.OFF);
                        }else{
                              esc.addSetKanjiFontMode(EscCommand.ENABLE.OFF, EscCommand.ENABLE.OFF, EscCommand.ENABLE.OFF);
                        }
                        esc.addText(content);"""

NEW = f"""                        // {MARKER}
                        boolean useKanji = false;
                        if (content != null) {{
                          for (int ci = 0; ci < content.length(); ) {{
                            int cp = content.codePointAt(ci);
                            if (cp >= 0x4E00 && cp <= 0x9FFF) {{ useKanji = true; break; }}
                            ci += Character.charCount(cp);
                          }}
                        }}
                        if (useKanji || fontZoom > 1) {{
                          EscCommand.ENABLE dw = fontZoom > 1 ? EscCommand.ENABLE.ON : EscCommand.ENABLE.OFF;
                          EscCommand.ENABLE dh = fontZoom > 1 ? EscCommand.ENABLE.ON : EscCommand.ENABLE.OFF;
                          esc.addSetKanjiFontMode(EscCommand.ENABLE.ON, dw, dh);
                        }} else {{
                          esc.addSetKanjiFontMode(EscCommand.ENABLE.OFF, EscCommand.ENABLE.OFF, EscCommand.ENABLE.OFF);
                        }}
                        esc.addText(content);"""


def patch_file(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"  already patched: {path}")
        return False
    if OLD not in text:
        print(f"  skip (pattern not found): {path}")
        return False
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"  patched: {path}")
    return True


def main() -> int:
    roots = []
    if len(sys.argv) > 1:
        roots.append(Path(sys.argv[1]))
    else:
        home = Path.home()
        roots.extend([home / ".pub-cache", home / "AppData" / "Local" / "Pub" / "Cache"])
    count = 0
    for root in roots:
        if not root.exists():
            continue
        for java in root.rglob(
            "bluetooth_print_v2-*/android/src/main/java/com/example/bluetooth_print/PrintContent.java"
        ):
            if patch_file(java):
                count += 1
    print(f"PrintContent Chinese patch done ({count} file(s) updated).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
