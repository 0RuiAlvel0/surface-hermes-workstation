#!/usr/bin/env bash
# clip-doctor — run this the moment a Ctrl+V pastes nothing.
# Tells you which side broke: KeePassXC never landed the selection, or the
# target app refused the paste. Metadata only — it never prints your clipboard text.
set -uo pipefail
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}"

printf 'time      : %s\n' "$(date '+%H:%M:%S')"
printf 'session   : %s\n' "$(loginctl show-session "$(loginctl | awk -v u="$USER" '$3==u{print $1; exit}')" -p Type --value 2>/dev/null || echo unknown)"

types=$(wl-paste --list-types 2>/dev/null)
if [[ -z "$types" ]]; then
    echo "clipboard : EMPTY — no application currently owns the selection"
    echo
    echo "VERDICT   : KeePassXC's copy never landed. This is the app side, not you."
    echo "            The countdown you saw is KeePassXC's timer; it is shown before"
    echo "            (and independently of) the compositor accepting the copy."
    exit 0
fi

bytes=$(wl-paste --no-newline 2>/dev/null | wc -c)
echo "clipboard : owned, $bytes bytes"
echo "types     : $(tr '\n' ' ' <<<"$types")"
if grep -qi 'kde-passwordManagerHint' <<<"$types"; then
    echo "secret    : yes (x-kde-passwordManagerHint present → content came from KeePassXC)"
else
    echo "secret    : no hint — content was NOT set by KeePassXC (something else owns it)"
fi
echo
echo "VERDICT   : the clipboard is populated. If your app still pastes nothing, the"
echo "            target app is dropping it; try pasting into a different app."
