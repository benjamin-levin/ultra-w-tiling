# Ultra-W Tiling for macOS

This is the macOS companion implementation for Ultra-W Tiling. It is a native Swift/AppKit menu-bar app that uses public macOS APIs:

- Accessibility APIs resize the focused window.
- Carbon global hotkeys switch between 1 through 8 columns; the menu and Option-drag C/X go up to 12.
- The menu bar icon shows `UW` over `<rows>:<columns>` for the display under the pointer. The menu has Columns and Rows submenus (1 to 12) that change that display only.
- A listen-only Core Graphics event tap watches Option-drag gestures.
- A transparent `NSPanel` draws the drag preview overlay.

## Build

On macOS with Xcode command line tools installed:

```bash
./scripts/build-app.sh
```

The app bundle is written to:

```text
macos/dist/Ultra-W Tiling.app
```

The build script ad-hoc signs the app by default. Set `CODESIGN_IDENTITY` to use a real signing identity.

## Run

Open the app bundle:

```bash
open "dist/Ultra-W Tiling.app"
```

Run `scripts/setup-signing.sh` once before the first build. It creates a local signing identity so macOS keeps the app's permissions across rebuilds; ad-hoc signed builds lose them every time.

On first run, grant Accessibility permission. If Option-drag detection does not start, grant Input Monitoring permission as well, then restart the app. The menu bar icon shows `UW` over `!` while a permission is missing, and the menu links to the right Privacy pane.

## Usage

- `Command+Option+1` through `Command+Option+8` switch the column count.
- Option-drag a focused window by its titlebar to select one segment.
- Option can be pressed or released at any point during a drag; the window only snaps if Option is held on release.
- Option+Shift-drag spans from the segment under the pointer when Shift was pressed to the release segment.
- While Option-dragging, `A` splits the target tile into one more row and `Z` removes a row (1 to 12). The row count is remembered, and Shift spans rows as well as columns.
- While Option-dragging, `C` adds a column and `X` removes one (1 to 12) on the display under the pointer.
- Every A/Z/C/X press shows the display's grid (for example "DELL U4919DW: 8 columns × 3 rows"). macOS often refuses notifications for a locally signed app, so the app falls back to its own banner at the top of the display.

The app is intentionally menu-bar only. It does not patch WindowServer or use private APIs.
