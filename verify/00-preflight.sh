#!/usr/bin/env bash
# Module 00 — preflight. Read-only. Never changes the machine.
. "$(dirname "$0")/_lib.sh"
echo "== 00-preflight"

. /etc/os-release 2>/dev/null
[ "${VERSION_ID:-}" = "24.04" ] && ok "Ubuntu 24.04 (${PRETTY_NAME})" \
  || fail "expected Ubuntu 24.04, found ${PRETTY_NAME:-unknown}"

t=$(session_type)
[ "$t" = "wayland" ] && ok "session type wayland" \
  || fail "session type is '${t:-unknown}' — this guide assumes Wayland (see README)"

g=$(gnome-shell --version 2>/dev/null | awk '{print $3}')
case "$g" in
  46*) ok "GNOME Shell $g" ;;
  "")  fail "gnome-shell not found" ;;
  *)   advisory "GNOME Shell $g — runbooks are written against 46; verify keybinding commands still apply" ;;
esac

has git && ok "git present ($(git --version | awk '{print $3}'))" || fail "git missing: apt install git"
sudo -n true 2>/dev/null && ok "passwordless sudo available" \
  || info "sudo will prompt for a password (expected; modules say when it is needed)"

avail=$(df --output=avail -BG / | tail -1 | tr -dc '0-9')
[ "${avail:-0}" -ge 8 ] && ok "${avail}G free on /" || fail "only ${avail:-0}G free on / — need >= 8G"

is_surface && ok "hardware: $(cat /sys/class/dmi/id/product_name)" \
  || advisory "not a Surface — modules 10/80/95 will be skipped"

[ -f "$(dirname "$0")/../machine.md" ] && ok "machine.md recorded" \
  || advisory "machine.md not created yet — write the recon findings there"

finish
