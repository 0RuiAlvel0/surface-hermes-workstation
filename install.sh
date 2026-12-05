#!/usr/bin/env bash
# install.sh — place this repo's scripts, units and config where they belong.
#
#   ./install.sh              everything
#   ./install.sh --module 40  one module's files
#   ./install.sh --dry-run    print what would happen
#
# Idempotent: symlinks are replaced, units are copied (not symlinked, so a
# `systemctl --user edit` drop-in keeps working), gsettings are only touched
# when a value differs. Nothing is enabled or started here — the runbooks do
# that, because enabling a unit before its precondition is how you get
# crash-loops that look like a broken install.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"
HSCRIPTS="$HOME/.local/share/hermes/scripts"
UNITS="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
NERU_CFG="${XDG_CONFIG_HOME:-$HOME/.config}/neru"
WEBAPP_CFG="${XDG_CONFIG_HOME:-$HOME/.config}/webapps"

module=""
dry=0
while [ $# -gt 0 ]; do
  case "$1" in
    --module) module="${2:-}"; shift 2 ;;
    --dry-run|-n) dry=1; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

run() { if [ $dry -eq 1 ]; then printf '  would: %s\n' "$*"; else "$@"; fi; }
link() { mkdir -p "$(dirname "$2")"; run ln -sfn "$1" "$2"; printf '  link %s\n' "$2"; }
copy() { mkdir -p "$(dirname "$2")"; run install -m "${3:-644}" "$1" "$2"; printf '  copy %s\n' "$2"; }
want() { [ -z "$module" ] || [ "$module" = "$1" ]; }

echo "install.sh — repo: $REPO${module:+  module: $module}"

# ---------------------------------------------------------------- module 20/30
if want 20 || want 30; then
  echo "== scripts -> $BIN"
  for s in focus-or-run focus_window webapp webapp_win.py webapp_ensure_ext.py \
           shortcuts ts-path-check dgpu-probe.sh surface-cam-toggle.sh \
           surface-cam-front.sh surface-cam-back.sh surface-cam-idle-check.sh \
           tailscale-switch.py; do
    [ -f "$REPO/scripts/$s" ] && link "$REPO/scripts/$s" "$BIN/$(basename "${s%.sh}")"
  done
  echo "== long-lived scripts -> $HSCRIPTS"
  for s in hermes-session-tray.py crash_tray.py watch_apport.sh handle_crash.sh \
           watch_systemd.sh guake_startup.sh clip-doctor.sh tailscale-askpass; do
    [ -f "$REPO/scripts/$s" ] && copy "$REPO/scripts/$s" "$HSCRIPTS/$s" 755
  done
  echo "== hermes session-status plugin"
  HP="${HERMES_HOME:-$HOME/.hermes}/plugins/hermes-session-status"
  for f in "$REPO"/config/plugins/hermes-session-status/*; do
    [ -f "$f" ] || continue
    copy "$f" "$HP/$(basename "$f")" 644
  done
fi

# ------------------------------------------------------------------- module 30
if want 30 || want 20; then
  echo "== user units -> $UNITS"
  for u in hermes-gateway hermes-session-tray hermes-crash-tray hermes-tray-watchdog \
           hermes-apport-watcher onedrive-mount tailscale-systray \
           surface-camera-front surface-camera-back surface-camera-idle; do
    for f in "$REPO/systemd/$u.service" "$REPO/systemd/$u.timer"; do
      [ -f "$f" ] && copy "$f" "$UNITS/$(basename "$f")" 644
    done
  done
  run systemctl --user daemon-reload
fi

# ------------------------------------------------------------------- module 40
if want 40; then
  echo "== neru config -> $NERU_CFG"
  mkdir -p "$NERU_CFG"
  for f in config.toml config.override.toml; do
    if [ -f "$NERU_CFG/$f" ] && ! cmp -s "$REPO/config/neru/$f" "$NERU_CFG/$f"; then
      run cp -n "$NERU_CFG/$f" "$NERU_CFG/$f.bak"
      printf '  backup %s.bak\n' "$NERU_CFG/$f"
    fi
    copy "$REPO/config/neru/$f" "$NERU_CFG/$f" 644
  done
fi

# ------------------------------------------------------------------- module 50
if want 50; then
  echo "== webapp definitions -> $WEBAPP_CFG"
  mkdir -p "$WEBAPP_CFG"
  for f in "$REPO"/config/webapps/*.conf; do
    [ -f "$f" ] && copy "$f" "$WEBAPP_CFG/$(basename "$f")" 644
  done
  echo "== keybindings"
  if [ $dry -eq 1 ]; then
    echo "  would: $REPO/config/keybindings.sh"
  else
    bash "$REPO/config/keybindings.sh"
  fi
fi

# ------------------------------------------------------------------- module 70
if want 70; then
  echo "== rclone config skeleton (never the real one)"
  if [ -f "$HOME/.config/rclone/rclone.conf" ]; then
    echo "  keep $HOME/.config/rclone/rclone.conf (already present)"
  else
    copy "$REPO/config/rclone/rclone.conf.example" "$HOME/.config/rclone/rclone.conf" 600
  fi
fi

echo
echo "done. Next: run the module's verify script, then enable its units as the runbook says."
