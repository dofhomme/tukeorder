#!/usr/bin/env bash
# 修补 pub-cache 里过时插件的 Android Gradle 配置（CI / 本地构建前执行）
set -euo pipefail

PATCH_FILE="$(cd "$(dirname "$0")" && pwd)/patches/bluetooth_print_v2-build.gradle"

find "${PUB_CACHE:-$HOME/.pub-cache}" -path '*/bluetooth_print_v2-*/android/build.gradle' 2>/dev/null | while read -r gradle; do
  echo "Patching: $gradle"
  cp "$PATCH_FILE" "$gradle"
done

echo "Android plugin patch done."
