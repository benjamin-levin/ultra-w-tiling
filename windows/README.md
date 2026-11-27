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

From Linux or macOS with [Zig](https://ziglang.org/download/) 0.13:

```bash
windows/build.sh
```

This writes `windows/dist/UltraWTiling.exe` (about 350 KB, no runtime to install) and the test window `uwz-testwin.exe`.

## Test

`tests/e2e.ps1` runs on an interactive Windows desktop with `UltraWTiling.exe` running and `uwz-testwin.exe` next to the script. It opens three test windows (tall, wide and square), drives real mouse and keyboard input with `SendInput`, and checks each window's visible frame against the expected cell: Alt snap, Alt released before the drop, Shift spans across columns and across a columns × rows rectangle, A/Z/C/X mid-drag, keys not reaching the app, a border resize with Alt held, and Ctrl+Alt+6. It saves screenshots of the overlay and banners.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File e2e.ps1 -ShotDir C:\uwztest\shots
```

On 2026-11-27 all 11 checks passed in a Windows 11 Pro VM (the Agent Windows image, Guesthouse GPU-PV on the host's integrated Radeon) at 1920 × 1080, 100% scaling.
