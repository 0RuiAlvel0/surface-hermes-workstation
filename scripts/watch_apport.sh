#!/bin/bash
# ~/.local/share/hermes/scripts/watch_apport.sh
#
# Watches /var/crash (apport) for new .crash files and spools a readable
# report into the Hermes crash inbox via handle_crash.sh.
#
# Apport writes two kinds of crash file:
#   native C/C++  -> has "Signal:", "Stacktrace:", "Architecture:", "Uname:"
#   Python        -> has "Traceback:", "PythonArgs:", "InterpreterPath:"
# The summary captures whichever is present so the inbox is self-contained.

set -u

CRASH_DIR="/var/crash"
BASE="$HOME/.local/share/hermes/crashes"
HANDLER="$HOME/.local/share/hermes/scripts/handle_crash.sh"
SEEN="$BASE/seen.lst"

mkdir -p "$BASE"
touch "$SEEN"

# extract <file> <field>  ->  value of a single-line apport key (first hit)
extract() {
  grep -m1 "^$2: " "$1" 2>/dev/null | sed "s/^$2: //"
}

# extract_block <file> <field> [maxlines]
# Captures a multiline field: the "Key:" line plus its indented continuation
# lines (tracebacks/stacktraces), stopping at the next unindented key.
extract_block() {
  awk -v k="$2" -v m="${3:-60}" '
    $0 ~ ("^" k ":") { sub(/^[^:]+:[[:space:]]*/, ""); if ($0 != "") { print; n++ } inb = 1; next }
    inb && /^[[:space:]]/ { print; n++; if (n >= m) exit; next }
    inb { exit }
  ' "$1" 2>/dev/null
}

process_file() {  # process_file <basename>
  local FILENAME="$1"
  local F="$CRASH_DIR/$FILENAME"
  local KEY

  # Dedupe across watcher restarts and moved_to+close_write double-fires.
  # Keyed on filename+mtime+size (NOT filename alone): apport reuses the same
  # filename for repeated crashes of the same binary+uid, so a filename-only
  # key would silently drop every crash after the first.
  KEY="$FILENAME $(stat -c '%Y %s' "$F" 2>/dev/null)"
  grep -qxF "$KEY" "$SEEN" 2>/dev/null && return 0

  if [ ! -r "$F" ]; then
    local OWNER
    OWNER=$(stat -c '%U' "$F" 2>/dev/null || echo unknown)
    echo "$KEY" >> "$SEEN"
    "$HANDLER" "$FILENAME" "Unreadable crash file (owned by '$OWNER'); inspect with: sudo cat $F"
    return 0
  fi

  local EXE PKG DATE CMD SUMMARY TRACE
  EXE=$(extract "$F" "ExecutablePath"); EXE=${EXE:-unknown}
  PKG=$(extract "$F" "Package");        PKG=${PKG:-unknown}
  DATE=$(extract "$F" "Date");          DATE=${DATE:-}
  CMD=$(extract "$F" "ProcCmdline");    CMD=${CMD:-unknown}

  SUMMARY="ExecutablePath: $EXE
Package: $PKG
Date: $DATE
ProcCmdline: $CMD
CrashFile: $F"

  if grep -q '^Traceback:' "$F" 2>/dev/null; then
    # Python crash
    local IPY PARGS SRC
    IPY=$(extract "$F" "InterpreterPath");   IPY=${IPY:-}
    PARGS=$(extract "$F" "PythonArgs");       PARGS=${PARGS:-}
    SRC=$(extract "$F" "SourcePackage");      SRC=${SRC:-}
    TRACE=$(extract_block "$F" "Traceback" 60)
    SUMMARY="$SUMMARY
CrashType: Python
InterpreterPath: $IPY
PythonArgs: $PARGS
SourcePackage: $SRC

Traceback:
$TRACE"
  else
    # Native C/C++ crash
    local SIG REL ARCH UN
    SIG=$(extract "$F" "Signal");            SIG=${SIG:-unknown}
    REL=$(extract "$F" "DistroRelease");     REL=${REL:-}
    ARCH=$(extract "$F" "Architecture");     ARCH=${ARCH:-}
    UN=$(extract "$F" "Uname");              UN=${UN:-}
    TRACE=$(extract_block "$F" "Stacktrace" 60)
    [ -z "$TRACE" ] && TRACE=$(extract_block "$F" "StacktraceTop" 60)
    SUMMARY="$SUMMARY
CrashType: Native
Signal: $SIG
DistroRelease: $REL
Architecture: $ARCH
Uname: $UN

Stacktrace:
$TRACE"
  fi

  echo "$KEY" >> "$SEEN"
  "$HANDLER" "$EXE" "$SUMMARY"
  return 0
}

# Initial scan for crashes already present before this watcher started.
for f in "$CRASH_DIR"/*.crash; do
  [ -e "$f" ] || continue
  process_file "$(basename "$f")"
done

# Live watch. close_write catches apport writing directly; moved_to catches
# whoopsie renaming files into the directory.
inotifywait -m -e close_write -e moved_to --format '%f' "$CRASH_DIR" 2>/dev/null |
while read -r FILENAME; do
  [[ "$FILENAME" == *.crash ]] || continue
  process_file "$FILENAME"
done
