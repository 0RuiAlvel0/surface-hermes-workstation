#!/usr/bin/env bash
# Module 60 — Tailscale.
. "$(dirname "$0")/_lib.sh"
echo "== 60-tailscale"

has tailscale && ok "tailscale CLI present ($(tailscale version 2>/dev/null | head -1))" \
  || fail "tailscale not installed"

systemctl is-active --quiet tailscaled && ok "tailscaled active" || fail "tailscaled not active"

unit_exists tailscale-systray.service \
  && { unit_active tailscale-systray.service && ok "tray active" || fail "tray not active"; } \
  || fail "tray unit not installed"

has tailscale-switch && ok "tailscale-switch panel installed" \
  || advisory "tailscale-switch not on PATH (Super+T target)"

has ts-path-check && ok "ts-path-check installed" || advisory "ts-path-check not installed"

st=$(tailscale status --json 2>/dev/null | grep -o '"BackendState": *"[^"]*"' | head -1 | cut -d'"' -f4)
[ -n "$st" ] && ok "backend state: $st" || advisory "could not read backend state (not logged in?)"
case "$st" in
  Running) : ;;
  NeedsLogin) advisory "needs login: run 'sudo tailscale up'" ;;
  "") : ;;
  *) advisory "backend state $st" ;;
esac

finish
