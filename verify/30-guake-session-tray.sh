#!/usr/bin/env bash
# Module 30 — Guake summon hook, session tray, crash tray, watchdog.
. "$(dirname "$0")/_lib.sh"
echo "== 30-guake-session-tray"

has guake && ok "guake installed" || fail "guake not installed"
gsettings get guake.general restore-tabs-startup 2>/dev/null | grep -q true \
  && ok "guake restores tabs at startup (trimmed by the hook)" || info "restore-tabs-startup=false"

ss=$(gsettings get guake.general startup-script 2>/dev/null | tr -d "'")
[ -n "$ss" ] && [ "$ss" != "''" ] && ok "guake startup hook: $ss" \
  || fail "guake startup-script is empty — Super+Enter will open a plain shell"

for u in hermes-session-tray.service hermes-crash-tray.service; do
  unit_exists "$u" && { unit_active "$u" && ok "$u active" || fail "$u not active"; } \
    || fail "$u not installed"
done

unit_exists hermes-tray-watchdog.timer \
  && { systemctl --user is-enabled --quiet hermes-tray-watchdog.timer \
        && ok "watchdog timer enabled" || fail "watchdog timer not enabled"; } \
  || fail "watchdog timer not installed"

unit_exists hermes-apport-watcher.service \
  && ok "apport watcher installed" || advisory "apport watcher not installed (crash spool empty)"

kb=$(gsettings get org.gnome.settings-daemon.plugins.media-keys custom-keybindings 2>/dev/null)
echo "$kb" | grep -q guake-toggle && ok "Super+Enter bound to guake-toggle" \
  || fail "guake-toggle keybinding missing (see runbook 50)"

finish
