#!/usr/bin/env bash
# Module 40 — neru keyboard-driven pointer.
. "$(dirname "$0")/_lib.sh"
echo "== 40-keyboard-mouse"

has neru && ok "neru on PATH" || fail "neru not on PATH"
unit_exists neru.service \
  && { unit_active neru.service && ok "neru.service active" || fail "neru.service not active"; } \
  || fail "neru.service not installed"

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/neru/config.toml"
[ -f "$cfg" ] && ok "config: $cfg" || fail "no neru config at $cfg"

if [ -f "$cfg" ]; then
  for chord in '"Ctrl+Enter"' '"Shift+Enter"' '"Alt+Enter"'; do
    grep -qF "$chord" "$cfg" && ok "hint chord $chord bound" || fail "hint chord $chord missing"
  done
  grep -qF 'Primary+Alt+S' "$cfg" && ok "scroll mode bound (Primary+Alt+S)" || fail "scroll binding missing"
  grep -qF 'Ctrl+Shift+Return' "$cfg" && ok "scroll-target picker bound (Ctrl+Shift+Return)" || fail "scroll picker missing"
  grep -q 'strategy contour' "$cfg" && ok "contour strategy (device-space pixels) in use" \
    || advisory "contour strategy not set — on HiDPI Wayland hints land in the top-left quadrant"
fi

# Caps Lock LED: the kernel's kbd-capslock trigger darkens it on key release
# (BUG-014) unless the udev rule has forced the trigger to none.
caps=0
for t in /sys/class/leds/input*::capslock/trigger; do
  [ -e "$t" ] || continue
  case "$(readlink -f "$(dirname "$t")/device" 2>/dev/null)" in */virtual/*) continue ;; esac
  caps=$((caps + 1))
  n=$(basename "$(dirname "$t")")
  if [ "$(grep -o '\[[a-z-]*\]' "$t" 2>/dev/null | tr -d '[]')" = none ]; then
    ok "caps LED trigger none ($n)"
  else
    fail "caps LED trigger not none ($n) — Caps Lock LED dies on release (BUG-014)"
  fi
done
[ "$caps" -eq 0 ] && advisory "no physical ::capslock LED node (keyboard detached?)"

finish
