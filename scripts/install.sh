#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KWIN_VERSION="${KWIN_VERSION:-6.6.6}"
KWIN_TARBALL_URL="${KWIN_TARBALL_URL:-https://invent.kde.org/plasma/kwin/-/archive/v${KWIN_VERSION}/kwin-v${KWIN_VERSION}.tar.gz}"
WORKDIR="${WORKDIR:-/tmp/kwin-ultrawide-zones}"
DEFAULT_SRC="$WORKDIR/kwin-v${KWIN_VERSION}"
SRC="${SRC:-$DEFAULT_SRC}"
BUILD="${BUILD:-$WORKDIR/build}"
STAGE="${STAGE:-$WORKDIR/stage}"
CONFIG_LOG="${CONFIG_LOG:-$WORKDIR/configure.log}"
BUILD_LOG="${BUILD_LOG:-$WORKDIR/build.log}"
PATCH_FILE="$REPO_ROOT/patches/kwin-${KWIN_VERSION}-ultrawide-zones.patch"
RESTART_KWIN="${RESTART_KWIN:-0}"

packages=(
  build-essential
  cmake
  curl
  dbus-user-session
  gettext
  extra-cmake-modules
  hwdata
  kscreenlocker-dev
  kwin-dev
  kwayland-dev
  libcanberra-dev
  libcap-dev
  libdisplay-info-dev
  libdrm-dev
  libegl-dev
  libeis-dev
  libepoxy-dev
  libfontconfig-dev
  libfreetype-dev
  libgbm-dev
  libglib2.0-bin
  libinput-dev
  libkf6auth-dev
  libkf6colorscheme-dev
  libkf6config-dev
  libkf6configwidgets-dev
  libkf6coreaddons-dev
  libkf6crash-dev
  libkf6dbusaddons-dev
  libkf6declarative-dev
  libkf6globalaccel-dev
  libkf6guiaddons-dev
  libkf6i18n-dev
  libkf6idletime-dev
  libkf6kcmutils-dev
  libkf6newstuff-dev
  libkf6notifications-dev
  libkf6package-dev
  libkf6service-dev
  libkf6svg-dev
  libkf6widgetsaddons-dev
  libkf6windowsystem-dev
  libkf6xmlgui-dev
  libkdecorations3-dev
  libkglobalacceld-dev
  knighttime-dev
  libkpipewire-dev
  liblcms2-dev
  libpipewire-0.3-dev
  libplasma-dev
  libplasmaactivities-dev
  libsystemd-dev
  libudev-dev
  libwayland-dev
  libx11-dev
  libx11-xcb-dev
  libxcb-composite0-dev
  libxcb-cursor-dev
  libxcb-damage0-dev
  libxcb-dri3-dev
  libxcb-glx0-dev
  libxcb-icccm4-dev
  libxcb-image0-dev
  libxcb-keysyms1-dev
  libxcb-present-dev
  libxcb-randr0-dev
  libxcb-render0-dev
  libxcb-res0-dev
  libxcb-shape0-dev
  libxcb-shm0-dev
  libxcb-sync-dev
  libxcb-util-dev
  libxcb-xfixes0-dev
  libxcb-xinerama0-dev
  libxcb-xinput-dev
  libxcb-xkb-dev
  libxcvt-dev
  libxkbcommon-dev
  libxkbcommon-x11-dev
  ninja-build
  patch
  pkg-config
  plasma-wayland-protocols
  python3-gi
  qt6-5compat-dev
  qt6-base-dev
  qt6-base-private-dev
  qt6-declarative-dev
  qt6-declarative-private-dev
  qt6-svg-dev
  qt6-sensors-dev
  qt6-tools-dev
  qt6-wayland-dev
  qt6-wayland-private-dev
  wayland-protocols
  xwayland
)

say() {
  printf '\n==> %s\n' "$*"
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

detected_kwin_version() {
  if command -v kwin_wayland >/dev/null 2>&1; then
    kwin_wayland --version 2>/dev/null | awk '{print $NF; exit}'
    return
  fi

  if command -v kwin_x11 >/dev/null 2>&1; then
    kwin_x11 --version 2>/dev/null | awk '{print $NF; exit}'
    return
  fi
}

confirm() {
  local installed_version
  installed_version="$(detected_kwin_version || true)"

  if [[ -n "$installed_version" && "$installed_version" != "$KWIN_VERSION" && "${ALLOW_VERSION_MISMATCH:-0}" != "1" ]]; then
    die "Installed KWin appears to be $installed_version, but this patch targets $KWIN_VERSION. Set ALLOW_VERSION_MISMATCH=1 only if you know the ABI risk."
  fi

  if [[ "${NOCONFIRM:-0}" == "1" ]]; then
    return
  fi

  cat <<EOF
This will build and install a patched KWin $KWIN_VERSION over package-managed KWin files.

The installer will:
  - install build dependencies with apt
  - download KWin $KWIN_VERSION source if SRC is not already set
  - apply $PATCH_FILE
  - build and stage the patched KWin
  - back up overwritten /usr files under /var/backups/kwin-ultrawidezones-*
  - atomically replace the staged KWin files in /usr
  - install the Ultrawide Zones KWin script and D-Bus service in your home directory
  - install the Ultrawide Zones panel widget and add it after your task manager
  - enable Meta+Alt+1 through Meta+Alt+8 shortcuts
  - disable the older external input watcher service, if it exists

EOF
  if [[ "$RESTART_KWIN" == "1" ]]; then
    echo "KWin restarts in place when this finishes (you will be asked first)."
  else
    echo "You must log out of Plasma Wayland and log back in after this finishes."
  fi

  read -r -p "Continue? [y/N] " answer
  case "$answer" in
    y|Y|yes|YES) ;;
    *) exit 0 ;;
  esac
}

missing_packages() {
  local package
  for package in "${packages[@]}"; do
    dpkg-query -W -f='${Status}\n' "$package" 2>/dev/null | grep -q '^install ok installed$' || echo "$package"
  done
}

install_dependencies() {
  if [[ -z "$(missing_packages)" ]]; then
    say "Build dependencies are already installed"
    return
  fi
  say "Validating sudo"
  sudo -v

  say "Updating apt metadata"
  sudo apt-get update

  say "Installing KWin build dependencies"
  sudo apt-get install -y "${packages[@]}"
}

prepare_source() {
  local tarball="$WORKDIR/kwin-v${KWIN_VERSION}.tar.gz"

  [[ -f "$PATCH_FILE" ]] || die "Missing patch file: $PATCH_FILE"
  mkdir -p "$WORKDIR"

  if [[ ! -f "$SRC/CMakeLists.txt" ]]; then
    say "Downloading KWin $KWIN_VERSION source"
    if [[ "$SRC" != "$DEFAULT_SRC" ]]; then
      die "SRC was set to $SRC, but it does not look like a KWin source tree"
    fi
    rm -rf "$DEFAULT_SRC"
    curl -L --fail "$KWIN_TARBALL_URL" -o "$tarball"
    tar -xzf "$tarball" -C "$WORKDIR"
  fi

  [[ -f "$SRC/CMakeLists.txt" ]] || die "KWin source tree not found: $SRC"

  if grep -q 'changeUltrawideColumns' "$SRC/src/window.cpp"; then
    say "KWin source is already patched"
    return
  fi

  say "Applying Ultrawide Zones KWin patch"
  patch -d "$SRC" -p1 < "$PATCH_FILE"
}

# Distro point releases (e.g. Ubuntu's KWin 6.6.6) build against slightly older
# Plasma libraries from the same 6.x series. Lower KWin's same-release dependency
# floor to the oldest installed one so configure accepts them, as the distro does.
align_dependency_versions() {
  local dep_version="${KWIN_DEP_VERSION:-}"
  if [[ -z "$dep_version" ]]; then
    dep_version="$(
      dpkg-query -W -f='${Version}\n' libkdecorations3-dev kwayland-dev knighttime-dev libplasma-dev libplasmaactivities-dev 2>/dev/null \
        | sed -E 's/^[0-9]+://; s/-.*$//' | sort -V | head -n 1
    )"
  fi
  [[ -n "$dep_version" ]] || die "Could not determine installed Plasma library versions; set KWIN_DEP_VERSION"
  [[ "${dep_version%.*}" == "${KWIN_VERSION%.*}" ]] || die "Installed Plasma libraries are $dep_version, which is not in the KWin ${KWIN_VERSION%.*} series"

  say "Building against Plasma libraries $dep_version"
  sed -i -E "s/^set\(PROJECT_DEP_VERSION \"[^\"]+\"\)/set(PROJECT_DEP_VERSION \"$dep_version\")/" "$SRC/CMakeLists.txt"
  grep -q "set(PROJECT_DEP_VERSION \"$dep_version\")" "$SRC/CMakeLists.txt" || die "Could not set PROJECT_DEP_VERSION in $SRC/CMakeLists.txt"
}

verify_patched_source() {
  grep -q 'changeUltrawideColumns' "$SRC/src/window.cpp" || die "KWin source is missing the Ultrawide Zones drag patch"
  grep -q 'QSizeF(0.05, 0.05)' "$SRC/src/tiles/tile.h" || die "KWin source is missing the smaller custom tile minimum"
}

configure_build() {
  mkdir -p "$WORKDIR"
  say "Configuring patched KWin"
  cmake \
    -S "$SRC" \
    -B "$BUILD" \
    -G Ninja \
    -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DCMAKE_INSTALL_PREFIX=/usr \
    -DBUILD_TESTING=OFF \
    2>&1 | tee "$CONFIG_LOG"
}

build_kwin() {
  say "Building patched KWin"
  cmake --build "$BUILD" --parallel "${JOBS:-$(nproc)}" 2>&1 | tee "$BUILD_LOG"
}

stage_install() {
  say "Staging install into $STAGE"
  rm -rf "$STAGE"
  DESTDIR="$STAGE" cmake --install "$BUILD"
  [[ -d "$STAGE/usr" ]] || die "Staged install did not produce $STAGE/usr"
}

install_staged_files() {
  local backup
  backup="/var/backups/kwin-ultrawidezones-$(date +%Y%m%d-%H%M%S)"

  say "Backing up overwritten files to $backup"
  sudo mkdir -p "$backup"
  while IFS= read -r -d '' staged; do
    local dest
    dest="${staged#$STAGE}"
    if [[ -e "$dest" || -L "$dest" ]]; then
      sudo cp -a --parents "$dest" "$backup"
    fi
  done < <(find "$STAGE" \( -type f -o -type l \) -print0)

  sudo tee "$backup/restore.sh" >/dev/null <<EOF
#!/usr/bin/env bash
set -euo pipefail
sudo cp -a "$backup/usr/." /usr/
sudo ldconfig
echo "Restored KWin files from $backup"
echo "Log out and back in for the restore to take effect."
EOF
  sudo chmod +x "$backup/restore.sh"

  say "Installing patched KWin files with atomic replacement"
  while IFS= read -r -d '' staged_dir; do
    local dest_dir
    dest_dir="${staged_dir#$STAGE}"
    sudo mkdir -p "$dest_dir"
  done < <(find "$STAGE/usr" -type d -print0)

  while IFS= read -r -d '' staged; do
    local dest parent base tmp
    dest="${staged#$STAGE}"
    parent="$(dirname "$dest")"
    base="$(basename "$dest")"
    tmp="$parent/.${base}.ultrawidezones.$$"
    sudo rm -rf "$tmp"
    sudo cp -a "$staged" "$tmp"
    sudo mv -Tf "$tmp" "$dest"
  done < <(find "$STAGE/usr" \( -type f -o -type l \) -print0)
  sudo ldconfig

  say "Backup created at $backup"
}

install_user_files() {
  local script_src="$REPO_ROOT/kwin-script/ultrawidezones"
  local script_dest="$HOME/.local/share/kwin/scripts/ultrawidezones"
  local service_src="$REPO_ROOT/service/ultrawidezones-service"
  local service_dest="$HOME/.local/bin/ultrawidezones-service"
  local dbus_dir="$HOME/.local/share/dbus-1/services"
  local dbus_file="$dbus_dir/org.powerhouse.UltrawideZones.service"

  say "Installing Ultrawide Zones KWin script and D-Bus service"
  [[ -f "$script_src/metadata.json" ]] || die "Missing script package: $script_src"
  [[ -f "$service_src" ]] || die "Missing D-Bus service: $service_src"

  mkdir -p "$(dirname "$script_dest")" "$(dirname "$service_dest")" "$dbus_dir"
  rm -rf "$script_dest"
  cp -a "$script_src" "$script_dest"
  install -m 0755 "$service_src" "$service_dest"

  cat > "$dbus_file" <<EOF
[D-BUS Service]
Name=org.powerhouse.UltrawideZones
Exec=$service_dest
EOF

  python3 - "$HOME/.config/kwinrc" "$HOME/.config/kglobalshortcutsrc" <<'PY'
from pathlib import Path
import sys

kwinrc = Path(sys.argv[1])
shortcuts = Path(sys.argv[2])


def read_lines(path):
    if path.exists():
        return path.read_text().splitlines()
    return []


def write_lines(path, lines):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n")


def section_bounds(lines, section):
    header = f"[{section}]"
    start = None
    for index, line in enumerate(lines):
        if line == header:
            start = index
            break
    if start is None:
        return None, None
    end = len(lines)
    for index in range(start + 1, len(lines)):
        if lines[index].startswith("["):
            end = index
            break
    return start, end


def set_key(lines, section, key, value):
    start, end = section_bounds(lines, section)
    entry = f"{key}={value}"
    if start is None:
        if lines and lines[-1] != "":
            lines.append("")
        lines.extend([f"[{section}]", entry])
        return lines

    prefix = f"{key}="
    for index in range(start + 1, end):
        if lines[index].startswith(prefix):
            lines[index] = entry
            return lines

    lines.insert(end, entry)
    return lines


def get_key(lines, section, key):
    start, end = section_bounds(lines, section)
    if start is None:
        return None

    prefix = f"{key}="
    for index in range(start + 1, end):
        if lines[index].startswith(prefix):
            return lines[index][len(prefix):]
    return None


kwin_lines = read_lines(kwinrc)
mode = get_key(kwin_lines, "UltrawideZones", "mode")
if mode not in {"1", "2", "3", "4", "5", "6", "7", "8"}:
    mode = "3"
kwin_lines = set_key(kwin_lines, "Plugins", "ultrawidezonesEnabled", "true")
kwin_lines = set_key(kwin_lines, "UltrawideZones", "mode", mode)
write_lines(kwinrc, kwin_lines)

shortcut_values = {
    "UltrawideZones1": "Meta+Alt+1,none,Ultrawide Zones: 1 Column",
    "UltrawideZones2": "Meta+Alt+2,none,Ultrawide Zones: 2 Columns",
    "UltrawideZones3": "Meta+Alt+3,none,Ultrawide Zones: 3 Columns",
    "UltrawideZones4": "Meta+Alt+4,none,Ultrawide Zones: 4 Columns",
    "UltrawideZones5": "Meta+Alt+5,none,Ultrawide Zones: 5 Columns",
    "UltrawideZones6": "Meta+Alt+6,none,Ultrawide Zones: 6 Columns",
    "UltrawideZones7": "Meta+Alt+7,none,Ultrawide Zones: 7 Columns",
    "UltrawideZones8": "Meta+Alt+8,none,Ultrawide Zones: 8 Columns",
    "UltrawideZonesSpanDrag": "none,none,Ultrawide Zones: Span Drag",
    "UltrawideZonesShiftDrag": "none,none,Ultrawide Zones: Shift Drag",
    "UltrawideZonesReleaseDrag": "none,none,Ultrawide Zones: Release Drag",
}
shortcut_lines = read_lines(shortcuts)
for key, value in shortcut_values.items():
    shortcut_lines = set_key(shortcut_lines, "kwin", key, value)
write_lines(shortcuts, shortcut_lines)
PY
}

# Adds the widget once, right after the task manager on the panel that holds
# it (or at the end of the first panel). Later runs leave its position alone.
PANEL_WIDGET_SCRIPT='
var id = "org.powerhouse.ultrawidezones";
var all = panels();
var present = all.some(function(p) {
    return p.widgets().some(function(w) { return w.type === id; });
});
if (present) {
    print("present");
} else if (all.length === 0) {
    print("no panel");
} else {
    var tasks = ["org.kde.plasma.icontasks", "org.kde.plasma.taskmanager"];
    var panel = all.filter(function(p) {
        return p.widgets().some(function(w) { return tasks.indexOf(w.type) !== -1; });
    })[0] || all[0];
    var added = panel.addWidget(id);
    var anchor = panel.widgets().filter(function(w) { return tasks.indexOf(w.type) !== -1; })[0];
    if (anchor) {
        panel.currentConfigGroup = ["General"];
        var order = String(panel.readConfig("AppletOrder") || "").split(";").filter(function(x) {
            return x !== "" && x !== String(added.id);
        });
        var at = order.indexOf(String(anchor.id));
        if (at !== -1) {
            order.splice(at + 1, 0, String(added.id));
            panel.writeConfig("AppletOrder", order.join(";"));
            panel.reloadConfig();
        }
    }
    print("added");
}
'

install_panel_widget() {
  local src="$REPO_ROOT/plasmoid/org.powerhouse.ultrawidezones"
  [[ -f "$src/metadata.json" ]] || die "Missing panel widget: $src"

  say "Installing Ultrawide Zones panel widget"
  kpackagetool6 -t Plasma/Applet -u "$src" >/dev/null 2>&1 \
    || kpackagetool6 -t Plasma/Applet -i "$src" >/dev/null \
    || die "Could not install the panel widget"

  if [[ "${SKIP_PANEL_WIDGET:-0}" == "1" ]]; then
    return
  fi
  local result
  result="$(qdbus6 org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$PANEL_WIDGET_SCRIPT" 2>&1 || true)"
  case "$result" in
    present) ;;
    added) echo "Added the Ultrawide Zones widget to your panel (after the task manager)." ;;
    *) echo "Could not add the panel widget automatically ($result); add \"Ultrawide Zones\" from Add Widgets." ;;
  esac
}

disable_external_watcher() {
  say "Disabling old external input watcher, if present"
  systemctl --user disable --now ultrawidezones-input-watcher.service >/dev/null 2>&1 || true
}

validate_user_files() {
  say "Validating installed user files"
  python3 - "$HOME/.local/bin/ultrawidezones-service" <<'PY'
from pathlib import Path
import ast
import sys

ast.parse(Path(sys.argv[1]).read_text())
PY
  if command -v node >/dev/null 2>&1; then
    node --check "$HOME/.local/share/kwin/scripts/ultrawidezones/contents/code/main.js"
  fi
}

# kwin_wayland --replace makes KWin exit with code 133, which
# kwin_wayland_wrapper treats as a restart request: it relaunches the installed
# (patched) kwin_wayland on the same Wayland socket, so the session survives.
# scripts/kwin-session.sh saves every window first, then relaunches the apps
# that could not reconnect and puts every window back where it was.
restart_kwin() {
  local session="$REPO_ROOT/scripts/kwin-session.sh"
  [[ "${XDG_SESSION_TYPE:-}" == "wayland" ]] || die "Not in a Wayland session; log out and back in to load KWin instead"
  pgrep -u "$USER" -f '^/usr/bin/kwin_wayland_wrapper' >/dev/null || die "kwin_wayland_wrapper is not running; log out and back in to load KWin instead"

  local old_pid closing answer
  old_pid="$(pgrep -u "$USER" -x kwin_wayland | head -n 1)"
  closing="$(bash "$session" closing)"

  say "Restarting KWin in place"
  if [[ -n "$closing" ]]; then
    echo "These apps cannot reconnect. They are relaunched afterwards, but unsaved work"
    echo "and anything running inside them (e.g. terminal sessions) is lost:"
    printf '  %s\n' $closing
  fi
  echo "KDE/Qt apps reconnect. Every window is put back where it was."
  echo "If the desktop does not come back, log out and back in."
  if [[ "${NOCONFIRM:-0}" != "1" ]]; then
    read -r -p "Restart KWin now? [y/N] " answer
    case "$answer" in
      y|Y|yes|YES) ;;
      *) echo "Skipped. Log out and back in to load the new KWin."; return ;;
    esac
  fi

  say "Saving window session"
  bash "$session" save || die "Could not save the window session; KWin was not restarted"

  kwin_wayland --replace >/dev/null 2>&1 || die "kwin_wayland --replace failed"

  local waited=0 new_pid=""
  while (( waited < 30 )); do
    sleep 1
    waited=$((waited + 1))
    new_pid="$(pgrep -u "$USER" -x kwin_wayland | head -n 1 || true)"
    if [[ -n "$new_pid" && "$new_pid" != "$old_pid" ]] \
      && busctl --user status org.kde.KWin >/dev/null 2>&1; then
      say "KWin restarted (pid $old_pid -> $new_pid) running $(kwin_wayland --version 2>/dev/null)"
      # Give reconnecting apps a moment to map their windows again.
      sleep 2
      bash "$session" restore || echo "Window restore failed; run scripts/kwin-session.sh restore to retry."
      return
    fi
  done
  die "KWin did not come back within 30 seconds; log out and back in"
}

# --user-only cannot update KWin itself. Say so when the patched KWin that is
# running is older than the one built or installed, since the C++ side (drag
# keys, outline, column rebuilds) then still behaves the old way.
warn_stale_kwin() {
  local installed built running_start
  installed="$(readlink -f "$(/sbin/ldconfig -p 2>/dev/null | awk '/libkwin\.so\.6 / { print $NF; exit }')" 2>/dev/null || true)"
  built="$(readlink -f "$BUILD/bin/libkwin.so.6" 2>/dev/null || true)"
  [[ -n "$installed" && -f "$installed" ]] || return 0

  if [[ -n "$built" && -f "$built" ]] && ! cmp -s "$built" "$installed"; then
    echo "WARNING: a newer patched KWin is built but not installed. Run: $0 --restart-kwin"
    return
  fi

  running_start="$(ps -o lstart= -p "$(pgrep -u "$USER" -x kwin_wayland | head -n 1)" 2>/dev/null || true)"
  if [[ -n "$running_start" ]] && (( $(date -d "$running_start" +%s) < $(stat -c %Y "$installed") )); then
    echo "WARNING: the installed KWin is newer than the running one. Run: $0 --restart-only"
  fi
}

reconfigure_kwin() {
  say "Requesting KWin reconfigure"
  busctl --user call org.kde.KWin /KWin org.kde.KWin reconfigure >/dev/null 2>&1 || true
}

main() {
  local user_only=0
  local build_only=0
  for arg in "$@"; do
    case "$arg" in
      --user-only) user_only=1 ;;
      --build-only) build_only=1 ;;
      --restart-kwin) RESTART_KWIN=1 ;;
      --restart-only) restart_kwin; return ;;
      *) die "Unknown option: $arg (use --build-only, --user-only, --restart-kwin or --restart-only)" ;;
    esac
  done

  # --build-only builds the patched KWin into a staging tree and stops: nothing
  # under /usr or your home directory changes (sudo only for missing apt packages).
  if [[ "$build_only" == "1" ]]; then
    install_dependencies
    prepare_source
    align_dependency_versions
    verify_patched_source
    configure_build
    build_kwin
    stage_install
    cat <<EOF

Built patched KWin $KWIN_VERSION, staged in $STAGE/usr (nothing installed).
Install it with ./scripts/install.sh (run with the same WORKDIR, it reuses this build).

Configure log: $CONFIG_LOG
Build log:     $BUILD_LOG
EOF
    return
  fi

  # --user-only refreshes the KWin script, D-Bus service and shortcuts in your
  # home directory without sudo or rebuilding KWin.
  if [[ "$user_only" == "1" ]]; then
    install_user_files
    install_panel_widget
    disable_external_watcher
    validate_user_files
    pkill -u "$USER" -f "$HOME/.local/bin/ultrawidezones-service" >/dev/null 2>&1 || true
    reconfigure_kwin
    # Reload the running script so the new code takes effect without logging out.
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ultrawidezones >/dev/null 2>&1 || true
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting start >/dev/null 2>&1 || true
    say "User files updated."
    warn_stale_kwin
    return
  fi

  confirm
  install_dependencies
  prepare_source
  align_dependency_versions
  verify_patched_source
  configure_build
  build_kwin
  stage_install
  install_staged_files
  install_user_files
  install_panel_widget
  disable_external_watcher
  validate_user_files
  reconfigure_kwin

  local load_step="Log out of Plasma Wayland and log back in (or run again with --restart-only)."
  if [[ "$RESTART_KWIN" == "1" ]]; then
    restart_kwin
    load_step="If KWin was not restarted above, log out and back in."
  fi

  cat <<EOF

Done.

Next steps:
  1. $load_step
  2. Use Meta+Alt+1 through Meta+Alt+8 to switch the active display's column count.
  3. Alt-drag selects one segment.
  4. Alt+Shift-drag spans from the first segment to the segment under the pointer.

Configure log: $CONFIG_LOG
Build log:     $BUILD_LOG
EOF
}

main "$@"
