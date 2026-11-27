#!/usr/bin/env bash
set -euo pipefail

# Saves and restores the window session around an in-place KWin restart
# (install.sh --restart-kwin / --restart-only).
#
#   kwin-session.sh closing   list apps that cannot survive a KWin restart
#   kwin-session.sh save      record every window and how to relaunch closing apps
#   kwin-session.sh restore   relaunch closed apps and put every window back
#
# Window contents are up to each app: browsers and Electron apps restore their
# own tabs and documents, while processes inside a closed terminal are gone.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/ultrawidezones"
SNAPSHOT="$STATE_DIR/windows.json"
SESSION="$STATE_DIR/session.json"
SCRIPT_NAME="ultrawidezones-session"
# Apps that open one window per launch and do not restore their own windows.
PER_WINDOW_APPS="${PER_WINDOW_APPS:-kitty alacritty foot wezterm-gui xterm}"

say() {
  printf '\n==> %s\n' "$*"
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

# Prints "pid name" for each process connected to KWin or Xwayland that cannot
# reconnect after a compositor restart. Sandboxed (Flatpak) apps connect
# through their own KWin socket, so every socket KWin or Xwayland listens on
# counts. Qt 6 Wayland apps with
# QT_WAYLAND_RECONNECT=1 (Plasma sets it) survive; everything else, including
# every X11 app, is closed.
closing_pids() {
  ss -xpH 2>/dev/null | awk '
    { client[$6] = $9 }
    $5 != "*" && $9 ~ /"(kwin_wayland|Xwayland)"/ {
      peer[$8] = ($9 ~ /Xwayland/) ? "x11" : "wayland"
    }
    END { for (p in peer) if (p in client) print peer[p], client[p] }' \
    | sed -nE 's/^([a-z0-9]+) users:\(\("([^"]+)",pid=([0-9]+).*/\1 \3 \2/p' \
    | while read -r kind pid name; do
        if [[ "$kind" == "wayland" ]] \
          && grep -q libQt6WaylandClient "/proc/$pid/maps" 2>/dev/null \
          && tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | grep -qx 'QT_WAYLAND_RECONNECT=1'; then
          continue
        fi
        printf '%s %s\n' "$pid" "$name"
      done | sort -u
}

kwin_scripting() {
  busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting "$@"
}

run_kwin_script() {
  local path="$1" id
  kwin_scripting unloadScript s "$SCRIPT_NAME" >/dev/null 2>&1 || true
  id="$(kwin_scripting loadScript ss "$path" "$SCRIPT_NAME" | awk '{print $2}')"
  [[ "$id" =~ ^[0-9]+$ ]] || die "KWin refused to load $path"
  busctl --user call org.kde.KWin "/Scripting/Script$id" org.kde.kwin.Script run >/dev/null
}

save() {
  mkdir -p "$STATE_DIR"
  rm -f "$SNAPSHOT"
  local closing
  closing="$(closing_pids)"

  run_kwin_script "$REPO_ROOT/scripts/kwin-session/save.js"
  local waited=0
  until [[ -s "$SNAPSHOT" ]]; do
    (( waited < 50 )) || die "KWin did not save the window list (is the Ultrawide Zones service installed? run install.sh --user-only)"
    sleep 0.2
    waited=$((waited + 1))
  done
  kwin_scripting unloadScript s "$SCRIPT_NAME" >/dev/null 2>&1 || true

  CLOSING="$closing" PER_WINDOW_APPS="$PER_WINDOW_APPS" python3 -I - "$SNAPSHOT" "$SESSION" <<'PY'
import json, os, shutil, sys
from pathlib import Path

snapshot = json.loads(Path(sys.argv[1]).read_text())
closing = {}
for line in os.environ["CLOSING"].splitlines():
    pid, _, name = line.partition(" ")
    closing[int(pid)] = name
per_window = set(os.environ["PER_WINDOW_APPS"].split())

data_dirs = [os.environ.get("XDG_DATA_HOME", str(Path.home() / ".local/share"))]
data_dirs += os.environ.get("XDG_DATA_DIRS", "/usr/local/share:/usr/share").split(":")

def desktop_id(app_id):
    # Snap desktop files are named <snap>_<app>.desktop.
    for d in filter(None, data_dirs):
        apps = Path(d, "applications")
        if (apps / f"{app_id}.desktop").is_file():
            return app_id
        for match in sorted(apps.glob(f"*_{app_id}.desktop")):
            return match.stem
    return None

def process_env(pid, key):
    try:
        for item in Path(f"/proc/{pid}/environ").read_bytes().split(b"\0"):
            if item.startswith(key.encode() + b"="):
                return item.split(b"=", 1)[1].decode(errors="replace")
    except OSError:
        pass
    return None

def launch_command(pid, desktop_file):
    # A desktop file launch goes through flatpak/snap wrappers correctly;
    # the raw command line of a sandboxed process does not.
    found = desktop_id(desktop_file) if desktop_file else None
    if found and shutil.which("gtk-launch"):
        return ["gtk-launch", found]
    try:
        argv = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
    except OSError:
        return None
    argv = [a.decode(errors="replace") for a in argv if a]
    if not argv:
        return None
    flatpak_id = process_env(pid, "FLATPAK_ID")
    if flatpak_id:
        return ["flatpak", "run", flatpak_id] + argv[1:]
    if argv[0].startswith("/snap/"):
        return ["/snap/bin/" + argv[0].split("/")[2]]
    return argv

apps = {}
for window in snapshot["windows"]:
    pid = window["pid"]
    if pid not in closing:
        continue
    app = apps.get(pid)
    if app is None:
        name = closing[pid]
        try:
            exe = os.path.basename(os.readlink(f"/proc/{pid}/exe"))
        except OSError:
            exe = name
        try:
            cwd = os.readlink(f"/proc/{pid}/cwd")
        except OSError:
            cwd = str(Path.home())
        app = apps[pid] = {
            "pid": pid,
            "name": name,
            "resourceClass": window["resourceClass"],
            "cwd": cwd,
            "launch": launch_command(pid, window["desktopFile"]),
            "perWindow": exe in per_window or name in per_window,
            "windows": 0,
        }
    app["windows"] += 1

session = {"saved": snapshot["saved"], "windows": snapshot["windows"], "apps": list(apps.values())}
Path(sys.argv[2]).write_text(json.dumps(session, indent=1))
print(f"Saved {len(snapshot['windows'])} windows; {len(apps)} apps will be relaunched:")
for app in apps.values():
    launch = " ".join(app["launch"] or ["(no launch command)"])
    count = f" x{app['windows']}" if app["perWindow"] and app["windows"] > 1 else ""
    print(f"  {app['name']}{count}: {launch}")
PY
}

restore() {
  [[ -s "$SESSION" ]] || die "No saved session at $SESSION; run kwin-session.sh save first"

  # Load the restore script before relaunching so it sees every new window.
  local script="$STATE_DIR/restore.js"
  {
    printf 'var SESSION = '
    cat "$SESSION"
    printf ';\n'
    cat "$REPO_ROOT/scripts/kwin-session/restore.js"
  } >"$script"
  run_kwin_script "$script"
  say "Restoring window placement (new windows are matched for 2 minutes)"

  python3 -I - "$SESSION" <<'PY'
import json, os, subprocess, sys, time
from pathlib import Path

session = json.loads(Path(sys.argv[1]).read_text())

def alive(app):
    try:
        return Path(f"/proc/{app['pid']}/comm").read_text().strip() == app["name"]
    except OSError:
        return False

# Give apps that lost the compositor a moment to exit.
deadline = time.time() + 5
while time.time() < deadline and any(alive(a) for a in session["apps"]):
    time.sleep(0.25)

for app in session["apps"]:
    if alive(app):
        print(f"  {app['name']}: still running, not relaunched (close and reopen it if it has no window)")
        continue
    if not app["launch"]:
        print(f"  {app['name']}: no launch command saved, open it yourself")
        continue
    count = app["windows"] if app["perWindow"] else 1
    for _ in range(count):
        cwd = app["cwd"] if os.path.isdir(app["cwd"]) else str(Path.home())
        subprocess.Popen(
            app["launch"], cwd=cwd, start_new_session=True,
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    print(f"  {app['name']}: relaunched" + (f" x{count}" if count > 1 else ""))
PY
}

case "${1:-}" in
  closing) closing_pids | awk '{print $2}' | sort -u ;;
  save) save ;;
  restore) restore ;;
  *) die "Usage: kwin-session.sh closing|save|restore" ;;
esac
