# Ultra-W Tiling

[![Ultra-W Tiling in 49 seconds: Alt-drag to snap, Shift to span, A/Z/C/X to change the grid](docs/ultra-w-tiling.gif)](docs/ultra-w-tiling.mp4)

*Click the preview for the full video (MP4, 49 s).*

Ultra-W Tiling is an ultrawide window tiling project for 32:9 displays. It provides fast horizontal zone picking for 1 through 12 equal columns.

The Linux implementation is a Plasma/KWin 6.6.6 customization. The macOS implementation is a native Swift/AppKit menu-bar app. The Windows implementation is a native Win32 tray app in `windows/` (see `windows/README.md`).

## Build from source

Download or clone the repository, then run the build for the system you are on:

| System | Run | Result | Needs |
|---|---|---|---|
| Linux (Plasma 6, KWin 6.6.6, apt) | `./build.sh` | Patched KWin, built and staged without installing anything. Install with `./scripts/install.sh`. | Build packages, installed with apt (asks for sudo only if some are missing) |
| macOS 13 or later | `./build.sh` | `macos/dist/Ultra-W Tiling.app` | Xcode command line tools (`xcode-select --install`) |
| Windows 10 or 11 (x64) | Double-click `build.cmd`, or run it in a terminal | `windows\dist\UltraWTiling.exe` | Nothing: it uses Zig, clang++ or MinGW g++ if installed, otherwise it downloads Zig (about 80 MB, checksum-verified) into `windows\.tools` |

`./build.sh windows` cross-builds the Windows app from Linux or macOS with [Zig](https://ziglang.org/download/) 0.13.

## Linux/KWin

The current behavior is:

- `Meta+Alt+1` through `Meta+Alt+8` switch the drag grid of the display the pointer is on (each display keeps its own count) and show a desktop notification.
- Alt-drag previews and drops a window into the single segment under the pointer.
- The Ultrawide Zones panel widget (added after your task manager by the installer) shows `UW` over `<rows>:<columns>` of the active display. Click it to pick a display and set its columns and rows (1 to 12).
- Alt+Shift-drag previews and drops a window across every segment from the drag start segment to the release segment.
- While Alt-dragging, `A`/`Z` add/remove a row and `C`/`X` add/remove a column on the display under the pointer. The window only snaps if Alt is still held on release. Each press shows a notification with the display's columns and rows.
- Existing tiled windows are preserved when switching modes.
- The old external input watcher is disabled; modifier detection happens inside KWin.

This repository contains a KWin script, a small D-Bus activation service, and a native KWin patch. The native patch is required because the stock KWin Shift overlay is owned by KWin itself, not by JavaScript KWin scripts.

### Supported Target

This is currently version-locked to KWin 6.6.6 on an apt-based Plasma 6 system. It was built for a local Plasma Wayland setup where KWin reports version `6.6.6`.

Do not apply the patch blindly to another KWin release. KWin has no stable internal ABI for this kind of compositor patch.

### Install

Run from the repository root:

```bash
./scripts/install.sh
```

The installer downloads KWin 6.6.6 source, applies `patches/kwin-6.6.6-ultrawide-zones.patch`, builds it, stages it, backs up overwritten `/usr` files under `/var/backups/kwin-ultrawidezones-*`, installs the KWin script and D-Bus service into your home directory, and enables the shortcut defaults.

After the installer finishes, log out of Plasma Wayland and log back in. To skip the logout, run `./scripts/install.sh --restart-kwin`: after installing it restarts KWin in place with `kwin_wayland --replace`. Qt/KDE apps reconnect; browsers, Electron, GTK and X11 apps cannot and are closed, and the installer lists them and asks first. `./scripts/install.sh --restart-only` does just the restart.

Around the restart, `scripts/kwin-session.sh` saves every window (desktop, position, size, maximized/minimized/fullscreen, stacking order and focus), relaunches the apps that closed (through their desktop file where one exists) and puts every window back as it reappears. What is inside a window is up to the app: browsers and Electron apps reload their own tabs and documents, but unsaved work and anything running in a closed terminal are lost (run tmux inside the terminal to keep sessions). `scripts/kwin-session.sh save` and `scripts/kwin-session.sh restore` also work on their own.

To update only the KWin script, D-Bus service and shortcuts (no sudo, no KWin rebuild, no logout), run `./scripts/install.sh --user-only`. To build without installing, run `./build.sh` (the same as `./scripts/install.sh --build-only`). It stages the patched KWin under `$WORKDIR/stage` and changes nothing under `/usr` or your home directory.

Useful environment variables:

- `NOCONFIRM=1` skips the interactive prompt.
- `WORKDIR=/path` changes the build workspace.
- `JOBS=8` limits parallel compile jobs (default: all cores).
- `SRC=/path/to/kwin-v6.6.6` uses an existing KWin source tree.
- `ALLOW_VERSION_MISMATCH=1` bypasses the installed KWin version guard.

### Usage

Use `Meta+Alt+1`, `Meta+Alt+2`, `Meta+Alt+3`, `Meta+Alt+4`, `Meta+Alt+5`, `Meta+Alt+6`, `Meta+Alt+7`, or `Meta+Alt+8` to choose the segmentation count for the active display. Each display remembers its own count.

Hold Alt while dragging a window to select one segment.

Hold Alt+Shift while dragging a window to span multiple adjacent segments. Start the drag over the first desired segment and release over the last desired segment.

### Restore

Each install writes a restore script under the newest `/var/backups/kwin-ultrawidezones-*` directory:

```bash
sudo /var/backups/kwin-ultrawidezones-YYYYMMDD-HHMMSS/restore.sh
```

Log out and back in after restoring. Reinstalling the distro KWin package also replaces the patched compositor files.

## macOS

The macOS implementation lives in `macos/`. It uses public macOS APIs rather than private WindowServer patches:

- Accessibility APIs move and resize the focused window.
- Carbon hotkeys switch modes with `Command+Option+1` through `Command+Option+8`.
- A listen-only Core Graphics event tap watches Option-drag gestures.
- A transparent AppKit overlay draws the zone preview.

Build it on macOS (`./build.sh` from the repository root runs the same script):

```bash
cd macos
./scripts/build-app.sh
open "dist/Ultra-W Tiling.app"
```

On first run, grant Accessibility permission. If drag detection does not start, grant Input Monitoring permission and restart the app.

macOS usage:

- `Command+Option+1` through `Command+Option+8` switch the drag grid of the display under the pointer. Each display keeps its own columns and rows.
- Option-drag a focused window by its titlebar to select one segment.
- Option can be pressed or released at any point during a drag; the window only snaps if Option is held on release.
- Option+Shift-drag spans multiple segments.
- While Option-dragging, `A` splits the target tile into one more row and `Z` removes a row (1 to 12). The row count is remembered, and Shift spans rows as well as columns.
- While Option-dragging, `C` adds a column and `X` removes one (1 to 12) on the display under the pointer.
- Every A/Z/C/X press shows the display's grid (for example "DELL U4919DW: 8 columns × 3 rows"). macOS often refuses notifications for a locally signed app, so the app falls back to its own banner at the top of the display.

## License

GPL-2.0-or-later. The patch modifies KWin GPL-2.0-or-later source files and remains under the same license.
