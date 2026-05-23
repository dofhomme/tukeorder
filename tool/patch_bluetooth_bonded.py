#!/usr/bin/env python3
"""修补 bluetooth_print_v2：扫描时加入系统已配对经典蓝牙设备（便携打印机必需）。"""
from __future__ import annotations

import sys
from pathlib import Path

MARKER = "// PATCH_TUKORDER_BONDED_DEVICES"

START_SCAN_OLD = """  private void startScan() throws IllegalStateException {
    BluetoothLeScanner scanner = mBluetoothAdapter.getBluetoothLeScanner();"""

START_SCAN_NEW = f"""  private void startScan() throws IllegalStateException {{
    {MARKER}
    if (mBluetoothAdapter != null) {{
      try {{
        for (BluetoothDevice device : mBluetoothAdapter.getBondedDevices()) {{
          if (device != null && device.getAddress() != null) {{
            invokeMethodUIThread("ScanResult", device);
          }}
        }}
      }} catch (SecurityException e) {{
        Log.w(TAG, "getBondedDevices: " + e.getMessage());
      }}
    }}

    BluetoothLeScanner scanner = mBluetoothAdapter.getBluetoothLeScanner();"""

BLE_CALLBACK_OLD = """      if(device != null && device.getName() != null){
        invokeMethodUIThread("ScanResult", device);
      }"""

BLE_CALLBACK_NEW = """      if(device != null && device.getAddress() != null){
        invokeMethodUIThread("ScanResult", device);
      }"""


def patch_file(path: Path) -> bool:
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"  already patched: {path}")
        return False
    changed = False
    if START_SCAN_OLD in text:
        text = text.replace(START_SCAN_OLD, START_SCAN_NEW)
        changed = True
    if BLE_CALLBACK_OLD in text:
        text = text.replace(BLE_CALLBACK_OLD, BLE_CALLBACK_NEW)
        changed = True
    if not changed:
        print(f"  skip (pattern not found): {path}")
        return False
    path.write_text(text, encoding="utf-8")
    print(f"  patched: {path}")
    return True


def main() -> int:
    roots = []
    if len(sys.argv) > 1:
        roots.append(Path(sys.argv[1]))
    else:
        home = Path.home()
        roots.extend(
            [
                home / ".pub-cache",
                home / "AppData" / "Local" / "Pub" / "Cache",
            ]
        )
    count = 0
    for root in roots:
        if not root.exists():
            continue
        for java in root.rglob("bluetooth_print_v2-*/android/src/main/java/com/example/bluetooth_print/BluetoothPrintPlugin.java"):
            if patch_file(java):
                count += 1
    print(f"Bonded-device patch done ({count} file(s) updated).")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
