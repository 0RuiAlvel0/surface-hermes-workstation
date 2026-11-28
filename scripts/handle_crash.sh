#!/bin/bash
# ~/.local/share/hermes/scripts/handle_crash.sh
#
# Crash-report SPOOLER. Watchers call this; it writes a structured report
# into the inbox that the Hermes agent reads ON DEMAND in the TUI. It does
# NOT launch Hermes itself: a TUI session has no inbound channel, so a
# detached `hermes -z` run lands in a different session and never reaches it.
#
# Usage: handle_crash.sh <program> <summary>
#   program = executable path or name (e.g. /usr/bin/guake, "guake", a unit)
#   summary = the crash/failure text to store
#
# Optional env: HERMES_CRASH_DIR overrides the base directory.

set -u

BASE="${HERMES_CRASH_DIR:-$HOME/.local/share/hermes/crashes}"
INBOX="$BASE/inbox"
IGNORE_FILE="$BASE/ignored.txt"
HISTORY="$HOME/.local/share/hermes/crash_history.log"

PROGRAM="${1:-unknown}"
SUMMARY="${2:-}"
# Backward-compat: a single argument is treated as the summary.
if [ -z "$SUMMARY" ]; then SUMMARY="$1"; PROGRAM="unknown"; fi

mkdir -p "$INBOX"

# --- ignore list -----------------------------------------------------------
# One entry per line (program name or path, '#' for comments). Matches are
# case-insensitive substring matches against the full path and its basename,
# so "guake" silences /usr/bin/guake.
if [ -f "$IGNORE_FILE" ]; then
  p_base="$(basename "$PROGRAM")"
  p_lower="$(printf '%s|%s' "$PROGRAM" "$p_base" | tr '[:upper:]' '[:lower:]')"
  while IFS= read -r entry; do
    case "$entry" in ''|'#'*) continue ;; esac
    e_lower="$(printf '%s' "$entry" | tr '[:upper:]' '[:lower:]')"
    if [[ "$p_lower" == *"$e_lower"* ]]; then
      echo "$(date '+%F %T') ignored (matches '$entry'): $PROGRAM" >> "$HISTORY"
      exit 0
    fi
  done < "$IGNORE_FILE"
fi

# --- spool ------------------------------------------------------------------
STAMP="$(date '+%Y%m%d-%H%M%S')"
SAFE="$(printf '%s' "$p_base" | tr -c '[:alnum:]._-' '_')"
SAFE="${SAFE:-unknown}"
OUT="$INBOX/${STAMP}-${SAFE}.txt"

{
  echo "Program: $PROGRAM"
  echo "Detected: $(date '+%F %T %Z')"
  echo "Source: crash watcher"
  echo "----------------------------------------"
  echo "$SUMMARY"
} > "$OUT"

echo "$(date '+%F %T') spooled $OUT ($PROGRAM)" >> "$HISTORY"
exit 0
