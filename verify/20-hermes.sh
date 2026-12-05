#!/usr/bin/env bash
# Module 20 — Hermes Agent.
. "$(dirname "$0")/_lib.sh"
echo "== 20-hermes"

has hermes && ok "hermes on PATH ($(command -v hermes))" \
  || fail "hermes not on PATH (runbook 20: install, then re-source ~/.profile)"

v=$(hermes --version 2>/dev/null | head -1)
[ -n "$v" ] && ok "${v}" || advisory "could not read hermes --version (a login shell may be needed)"

unit_exists hermes-gateway.service \
  && { unit_active hermes-gateway.service && ok "hermes-gateway.service active" \
        || fail "hermes-gateway.service exists but is not active"; } \
  || fail "hermes-gateway.service not installed"

d="${HERMES_HOME:-$HOME/.hermes}/plugins/hermes-session-status"
[ -d "$d" ] && ok "plugin hermes-session-status present" \
  || fail "plugin hermes-session-status missing — './install.sh --module 20' places it; without it the tray never shows 'needs attention'"

[ -f "${HERMES_HOME:-$HOME/.hermes}/config.yaml" ] && ok "config.yaml present" \
  || fail "no config.yaml — model provider not configured"

finish
