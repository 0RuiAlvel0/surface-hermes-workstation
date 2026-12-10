#!/usr/bin/env bash
# capslock-led-fix.sh — stop the kernel's kbd-capslock trigger from killing the
# Caps Lock LED on key release.
#
# Symptom it fixes
#   Press Caps Lock: the LED lights, the lock engages, and the light goes dark
#   the moment the key comes back up. The lock still works, so the only cost is
#   that you cannot see whether it is on (BUG-014).
#
# Why a udev rule and not a one-off write
#   drivers/input/input-leds.c registers every ::capslock LED classdev with
#   "kbd-capslock" as its default trigger. With it active the LED follows EV_LED
#   events from *any* keyboard — including neru's uinput proxy node — instead of
#   only direct writes to its own device, so the compositor's key-release update
#   clears it. The kernel re-applies that default on every enumeration
#   (detach/attach, suspend), so the rule has to be installed rather than the
#   node poked once.
#
# Usage
#   sudo scripts/capslock-led-fix.sh            # install (idempotent)
#   scripts/capslock-led-fix.sh --check         # read-only: print every trigger
#   sudo scripts/capslock-led-fix.sh --remove   # restore the kernel default
set -euo pipefail

RULE=/etc/udev/rules.d/99-capslock-led-trigger.rules
SRC="$(cd "$(dirname "$0")" && pwd)/../config/udev/99-capslock-led-trigger.rules"

trigger_of() { grep -o '\[[a-z-]*\]' "$1" 2>/dev/null | tr -d '[]'; }

nodes() { ls /sys/class/leds/input*::capslock/trigger 2>/dev/null || true; }

# The real keyboard only: uinput nodes live under /sys/devices/virtual.
physical() {
  for t in $(nodes); do
    case "$(readlink -f "$(dirname "$t")/device")" in
      */virtual/*) continue ;;
    esac
    echo "$t"
  done
}

show() {
  for t in $(nodes); do
    printf '  %-38s %s\n' "$(basename "$(dirname "$t")")" "$(trigger_of "$t")"
  done
}

check() {
  rc=0
  echo "caps LED trigger state:"
  show
  for t in $(physical); do
    trig=$(trigger_of "$t")
    if [ "$trig" = none ]; then
      echo "  ok       $(basename "$(dirname "$t")"): none"
    else
      echo "  FAIL     $(basename "$(dirname "$t")"): ${trig:-unknown} — the LED dies on key release"
      rc=1
    fi
  done
  if [ -z "$(physical)" ]; then
    echo "  advisory no physical ::capslock LED node (keyboard detached?)"
  fi
  return $rc
}

case "${1:---install}" in
  --check)
    check
    ;;
  --install)
    [ "$(id -u)" -eq 0 ] || { echo "run as root: sudo $0" >&2; exit 1; }
    install -Dm644 "$SRC" "$RULE"
    udevadm control --reload-rules
    udevadm trigger --subsystem-match=leds
    sleep 1
    echo "installed $RULE"
    check
    ;;
  --remove)
    [ "$(id -u)" -eq 0 ] || { echo "run as root: sudo $0" >&2; exit 1; }
    rm -f "$RULE"
    udevadm control --reload-rules
    for t in $(physical); do
      echo kbd-capslock > "$t" 2>/dev/null || true
    done
    echo "removed $RULE — kernel default restored, the bug is back"
    check || true
    ;;
  *)
    echo "unknown option: $1 (use --install, --check, --remove)" >&2
    exit 2
    ;;
esac
