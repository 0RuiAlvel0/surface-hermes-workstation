#!/usr/bin/env bash
# Module -1 — bootstrap. Is hour zero actually done?
# Read-only. Runs before an agent exists, and again from verify-all afterwards.
. "$(dirname "$0")/_lib.sh"
echo "== -1-bootstrap"

. /etc/os-release 2>/dev/null
[ "${VERSION_ID:-}" = "24.04" ] && ok "Ubuntu 24.04 (${PRETTY_NAME})" \
  || fail "expected Ubuntu 24.04, found ${PRETTY_NAME:-unknown}"

t=$(session_type)
[ "$t" = "wayland" ] && ok "session type wayland" \
  || fail "session type is '${t:-unknown}' — log out and pick 'Ubuntu on Wayland'"

enc=no
lsblk -o FSTYPE -n 2>/dev/null | grep -q crypto_LUKS && enc=yes
if [ "$enc" = yes ]; then
  ok "root is on LUKS"
else
  advisory "root is not encrypted — module 05 is installer-time only; this cannot be fixed now (see KNOWN-LIMITS)"
fi

has git && ok "git present" || fail "git missing: apt install git"
has curl && ok "curl present" || fail "curl missing: apt install curl"
has jq && ok "jq present" || advisory "jq missing: apt install jq (some scripts use it)"

dpkg -s gnome-shell-extension-appindicator >/dev/null 2>&1 \
  && ok "appindicator extension installed" \
  || fail "gnome-shell-extension-appindicator missing — tray icons will be invisible"

has gnome-shell && ok "gnome-shell present" || fail "gnome-shell not found — is this a GNOME desktop?"

if has hermes; then
  ok "hermes on PATH ($(command -v hermes))"
  unit_active hermes-gateway.service && ok "hermes-gateway.service active" \
    || fail "hermes-gateway.service not active: hermes gateway install, then check status"
  p="${HERMES_HOME:-$HOME/.hermes}/plugins/hermes-session-status"
  [ -d "$p" ] && ok "plugin hermes-session-status present" \
    || fail "plugin missing: ./install.sh --module 20 (needed for 'needs attention')"
  cfg="${HERMES_HOME:-$HOME/.hermes}/config.yaml"
  env="${HERMES_HOME:-$HOME/.hermes}/.env"
  [ -f "$cfg" ] && ok "config.yaml present" || fail "no config.yaml — run hermes setup"
  if [ -f "$env" ]; then
    m=$(stat -c '%a' "$env" 2>/dev/null)
    [ "$m" = 600 ] && ok ".env is mode 600" || advisory ".env mode $m — chmod 600 (it holds API keys)"
  else
    advisory "no ~/.hermes/.env — fine if the provider is local; otherwise hermes setup writes it"
  fi
else
  fail "hermes not on PATH (step 8: install, then exec \$SHELL -l)"
  info "remaining checks needing hermes skipped"
fi

is_surface && ok "hardware is a Surface — modules 10/80/95 apply" \
  || advisory "not a Surface — 10/80/95 are gated off; everything else applies"

finish
