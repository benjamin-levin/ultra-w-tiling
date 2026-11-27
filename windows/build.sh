#!/usr/bin/env bash
# Cross-compiles Ultra-W Tiling for Windows (x64) from Linux or macOS with Zig,
# which ships the MinGW headers and libraries. Output: windows/dist/.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v zig >/dev/null || { echo "zig not found (https://ziglang.org/download/)" >&2; exit 1; }
mkdir -p "$ROOT/dist"

flags=(-target x86_64-windows-gnu -O2 -std=c++20 -fno-exceptions -fno-rtti -Wl,--subsystem,windows)
zig c++ "${flags[@]}" -Wall -Wextra -Wno-unused-parameter -o "$ROOT/dist/UltraWTiling.exe" \
  "$ROOT/src/ultrawtiling.cpp" -luser32 -lgdi32 -lshell32 -ldwmapi -ladvapi32
# Test helpers used by tests/e2e*.ps1.
zig c++ "${flags[@]}" -o "$ROOT/dist/uwz-testwin.exe" "$ROOT/tests/testwin.cpp" -luser32 -lgdi32 -lshell32
zig c++ -target x86_64-windows-gnu -O2 -std=c++20 -municode -o "$ROOT/dist/uwz-display.exe" "$ROOT/tests/display.cpp" \
  -luser32 -lshcore

echo "Built $ROOT/dist/UltraWTiling.exe"
