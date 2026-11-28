#!/bin/bash
# ~/.local/share/hermes/scripts/watch_systemd.sh
#
# Follows the systemd journal for failed unit transitions and spools each
# into the Hermes crash inbox via handle_crash.sh. Not currently enabled as
# a service; run it manually or wire up a systemd user unit if wanted.

set -u
HANDLER="$HOME/.local/share/hermes/scripts/handle_crash.sh"

journalctl -p 3 -n 0 -f --output=cat 2>/dev/null |
  grep --line-buffered -E "Failed to start|Unit .* entered failed state" |
  while IFS= read -r LINE; do
    UNIT=$(printf '%s' "$LINE" |
      grep -oE 'Failed to start [^ ]+|Unit [^ ]+ entered failed state' |
      sed -E 's/Failed to start //; s/Unit //; s/ entered failed state//' | head -1)
    UNIT=${UNIT:-systemd}
    "$HANDLER" "$UNIT" "$LINE"
  done
