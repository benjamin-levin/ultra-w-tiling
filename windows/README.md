# Ultra-W Tiling for Windows

A single-file tray app for Windows 10 and 11 (x64). It works like the Linux and macOS versions: each display has its own grid of columns and rows (1 to 12 each), and you snap windows into it while dragging.

## Use

- Drag a window by its title bar and hold **Alt** at any point: a grid preview appears over the display under the pointer. Release the mouse with Alt still held to snap the window into the highlighted cell. Release Alt before dropping for a normal move.
- Add **Shift** to span: the selection stretches from the cell where Shift was pressed to the cell under the pointer, across columns and rows.
- While Alt-dragging: **A** adds a row, **Z** removes one, **C** adds a column, **X** removes one, on the display under the pointer. Each press shows a banner such as `DISPLAY1: 8 columns × 3 rows`. These keys never reach the dragged app.
- **Ctrl+Alt+1** through **Ctrl+Alt+8** set the column count of the active display (the one holding the last focused window).
- The tray icon shows `UW` over `<rows>:<columns>` for the active display. Click it for **Columns** and **Rows** menus (one submenu per display when there are several), **Start at sign-in**, and **Quit**. Windows 11 puts new tray icons in the overflow (`^`) at first; drag it onto the taskbar to keep it visible.

Settings live in `HKCU\Software\UltraWTiling\Displays` (one `columns,rows` value per display). A log is written to `%LOCALAPPDATA%\UltraWTiling\ultrawtiling.log`. `UltraWTiling.exe --exit` closes a running copy.

## Build

On Windows, double-click `build.cmd` in the repository root, or run it in a terminal (it calls `windows\build.ps1`). It uses the first compiler it finds: `zig`, `clang++` or MinGW-w64 `g++` on `PATH`. With none, it downloads Zig 0.13 (about 80 MB, no installer, no admin rights) into `windows\.tools`, after checking it against the SHA-256 that ziglang.org publishes. `-NoDownload` turns the download off. The first Zig build takes about 1.5 minutes, because Zig compiles its C++ runtime (warnings from files under `zig\lib` are expected). Later builds take a few seconds.

From Linux or macOS with [Zig](https://ziglang.org/download/) 0.13:

```bash
windows/build.sh
```

Both write `windows/dist/UltraWTiling.exe` (about 350 KB, no runtime to install) and the test helpers `uwz-testwin.exe` and `uwz-display.exe`.

## Displays and scaling

Each display keeps its own grid, and Alt-drags work across displays with different scaling: a window dragged onto another display snaps into that display's grid, and an app that resizes itself for the new scale is placed again once it settles. One known limit: an old DPI-unaware app snapped to the left edge of a display next to a display with a different scale can land up to 3 px off, because Windows rounds its position there; inner cells are exact.

## Test

The tests run on an interactive Windows desktop with `UltraWTiling.exe` running and `uwz-testwin.exe`, `uwz-display.exe` and `common.ps1` next to the scripts. They drive real mouse and keyboard input with `SendInput` and check each window's visible frame against the expected cell. They save screenshots.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File e2e.ps1 -ShotDir C:\uwztest\shots
powershell -NoProfile -ExecutionPolicy Bypass -File e2e-displays.ps1 -Part main
```

- **`e2e.ps1`**, on the primary display: Alt snap, Alt released before the drop, Shift spans across columns and across a columns × rows rectangle, A/Z/C/X mid-drag, keys not reaching the app, a border resize with Alt held, and Ctrl+Alt+6.
- **`e2e-displays.ps1 -Part main`**, with two displays: snaps on each display and across them, with DPI-aware and DPI-unaware apps. A over one display leaves the other's grid alone. Releasing Alt after a drag never opens the app's menu bar, and a plain Alt tap still does. It clicks through the tray submenus with the mouse and turns on Start at sign-in.
- **`e2e-displays.ps1 -Part signin`**, after signing out and in: the app was started by Explorer. It turns Start at sign-in off again and checks that Quit closes the app.
- **`e2e-displays.ps1 -Part tray`**: the tray clicks on a single display.

`uwz-display.exe list | modes DEVICE | mode DEVICE W H | scale DEVICE PERCENT` lists displays and changes their resolution or scaling without signing out.

On 2026-11-27 all of these passed in a Windows 11 Pro VM (the Agent Windows image, with Guesthouse GPU-PV on the host's integrated Radeon):

| Setup | Test | Result |
|---|---|---|
| 1920 × 1080 at 100% | `e2e.ps1` | 11 of 11 |
| 1920 × 1080 at 125%, plus 2560 × 1440 at 150% | `e2e-displays.ps1 -Part main` | 20 of 20 |
| 1920 × 1080 at 125%, plus 2560 × 1440 at 150% | `e2e.ps1` | 11 of 11 |
| After a reboot | `e2e-displays.ps1 -Part signin` | 8 of 8 |
| One display at 125% | `e2e-displays.ps1 -Part tray` | 3 of 3 |
| One display at 150% | `e2e.ps1` | 11 of 11 |
