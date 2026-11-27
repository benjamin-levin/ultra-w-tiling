#!/usr/bin/env bash
# Builds Ultra-W Tiling from source for the system you run it on:
#
#   Linux   ./build.sh   patched KWin 6.6.6, staged only (scripts/install.sh --build-only).
#                        Install with ./scripts/install.sh.
#   macOS   ./build.sh   macos/dist/Ultra-W Tiling.app (Xcode command line tools).
#   Windows build.cmd    windows\dist\UltraWTiling.exe (or run this in Git Bash/MSYS2).
#
# ./build.sh windows cross-builds the Windows app from Linux or macOS with Zig.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
target="${1:-}"
if [[ -z "$target" ]]; then
  case "$(uname -s)" in
    Linux) target=linux ;;
    Darwin) target=macos ;;
    MINGW* | MSYS* | CYGWIN*) target=windows-native ;;
    *) echo "Unsupported system: $(uname -s)" >&2; exit 1 ;;
  esac
fi

case "$target" in
  linux) exec "$ROOT/scripts/install.sh" --build-only ;;
  macos) exec "$ROOT/macos/scripts/build-app.sh" ;;
  windows) exec "$ROOT/windows/build.sh" ;;
  windows-native) exec powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$ROOT/windows/build.ps1")" ;;
  *) echo "usage: ./build.sh [linux|macos|windows]" >&2; exit 2 ;;
esac
