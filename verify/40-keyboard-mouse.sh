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

finish
