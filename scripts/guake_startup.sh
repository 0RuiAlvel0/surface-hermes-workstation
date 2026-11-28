#!/bin/bash
# Guake startup hook — invoked by guake's org.guake.general startup-script.
#
# IMPORTANT: Guake runs this as a DETACHED subprocess with stdin/stdout/stderr
# closed — NOT inside a terminal. A bare `exec hermes --tui` therefore dies
# with no TTY (it shows up as a <defunct> child of guake). To give the TUI a
# real terminal, wait for Guake's D-Bus remote control to come up, then ask
# Guake to type the command into a terminal tab itself.
#
# Must use the ABSOLUTE path to hermes: guake launches this with its own
# desktop-session environment, which does not include ~/.local/bin.
# (To resume a specific session, append e.g. ` --continue main` to the command
# on the last line.)
#
# WHAT THIS DOES — on the FIRST guake start after a reboot only:
#   1. trims the restored session tabs down to a single tab (guake.general
#      restore-tabs-startup reopens every tab that was open at last shutdown;
#      that is why a boot used to show several tabs),
#   2. runs the TUI in that one tab.
# On any later guake start within the same boot (quit + relaunch, guake
# restart) it does nothing at all: restored tabs stay exactly as they were.
# The reset boundary is the boot id, i.e. "power off / reboot".

HERMES="${HOME}/.local/bin/hermes"
DBUS_NAME=org.guake3.RemoteControl
DBUS_PATH=/org/guake3/RemoteControl
STATE_DIR="${HOME}/.local/state/hermes"
STAMP="$STATE_DIR/guake-startup.boot-id"
LOG="$STATE_DIR/guake-startup.log"
LOCK="$STATE_DIR/guake-startup.lock"

mkdir -p "$STATE_DIR"

# keep the log bounded (it gains a few lines per boot)
if [ -f "$LOG" ] && [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt 200000 ]; then
    tail -n 200 "$LOG" > "$LOG.tmp" && mv -f "$LOG.tmp" "$LOG"
fi

log() { printf '%s %s\n' "$(date -Is)" "$*" >> "$LOG"; }

# never run twice concurrently
exec 9> "$LOCK"
flock -n 9 || exit 0

rc() { busctl --user call "$DBUS_NAME" "$DBUS_PATH" "$DBUS_NAME" "$@" 2>>"$LOG"; }
num() { awk '{print $2}'; }

# Guake's main loop only starts dispatching D-Bus calls once Gtk.main() runs,
# a moment after this script is spawned. Poll until the interface actually
# answers — do NOT use `guake --is-visible` here, because before the name is
# owned it would try to spawn a second Guake instance.
ready=0
for _ in $(seq 1 40); do
    if [ -n "$(rc get_tab_count)" ]; then ready=1; break; fi
    sleep 0.5
done
if [ "$ready" != 1 ]; then
    log "ERROR: guake D-Bus interface never answered; nothing done"
    exit 1
fi

BOOT=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
if [ -n "$BOOT" ]; then
    if [ "$(cat "$STAMP" 2>/dev/null)" = "$BOOT" ]; then
        log "boot $BOOT already handled — leaving restored tabs untouched"
        exit 0
    fi
    printf '%s' "$BOOT" > "$STAMP"
fi

# Close tabs from the last index down to $1, re-checking the selection before
# every close so a misbehaving select_tab can never close the wrong tab.
trim_tabs() {
    local keep=$1 count last sel guard=0
    count=$(rc get_tab_count | num)
    while [ "${count:-0}" -gt "$keep" ] && [ "$guard" -lt 20 ]; do
        guard=$((guard + 1))
        last=$((count - 1))
        rc select_tab i "$last" >/dev/null
        sel=$(rc get_selected_tab | num)
        if [ "$sel" != "$last" ]; then
            log "ABORT trim: select_tab $last reported selected=$sel (count=$count)"
            return 1
        fi
        rc close_tab >/dev/null
        count=$(rc get_tab_count | num)
    done
    log "trimmed to ${count:-?} tab(s)"
}

trim_tabs 1
rc select_tab i 0 >/dev/null

# Feed the command into the tab's shell (Guake adds a tab if none).
guake -e "$HERMES --tui" >>"$LOG" 2>&1
log "launched: $HERMES --tui"
