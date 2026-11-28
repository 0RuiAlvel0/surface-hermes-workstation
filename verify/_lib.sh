#!/usr/bin/env bash
# verify/_lib.sh — shared helpers for module verify scripts.
# Contract: a verify script exits 0 when every check passes, 1 otherwise.
#   ok       a requirement is met
#   fail     a requirement is not met (blocks the module)
#   advisory a fact the human should know, but that cannot or need not be fixed here
#   info     detail under a previous line
set -uo pipefail
_pass=0; _fail=0; _adv=0
ok()   { printf '  ok       %s\n' "$*"; _pass=$((_pass+1)); }
fail() { printf '  FAIL     %s\n' "$*"; _fail=$((_fail+1)); }
advisory() { printf '  advisory %s\n' "$*"; _adv=$((_adv+1)); }
info() { printf '           %s\n' "$*"; }
has()  { command -v "$1" >/dev/null 2>&1; }
is_surface() { grep -qi surface /sys/class/dmi/id/product_name 2>/dev/null; }
unit_exists() { systemctl --user cat "$1" >/dev/null 2>&1; }
unit_active() { systemctl --user is-active --quiet "$1"; }
session_type() {
  if [ -n "${XDG_SESSION_TYPE:-}" ]; then echo "$XDG_SESSION_TYPE"; return; fi
  loginctl show-session "$(loginctl show-user "$USER" -p Display --value 2>/dev/null)" -p Type --value 2>/dev/null
}
finish() {
  printf '  -- %d passed, %d failed, %d advisory\n' "$_pass" "$_fail" "$_adv"
  [ "$_fail" -eq 0 ]
}
