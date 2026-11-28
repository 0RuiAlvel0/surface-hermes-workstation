#!/usr/bin/env bash
# Module 10 — linux-surface kernel and Surface daemons.
. "$(dirname "$0")/_lib.sh"
echo "== 10-base-os"

if ! is_surface; then
  advisory "not a Surface — module skipped by design"
  finish; exit $?
fi

r=$(uname -r)
case "$r" in
  *-surface) ok "running a linux-surface kernel: $r" ;;
  *)         fail "running $r, not a linux-surface kernel (see runbook 10)" ;;
esac

dpkg -l linux-image-surface 2>/dev/null | grep -q '^ii' \
  && ok "linux-image-surface installed ($(dpkg-query -W -f='${Version}' linux-image-surface 2>/dev/null))" \
  || fail "linux-image-surface not installed"

systemctl is-active --quiet iptsd@dev-hidraw2.service 2>/dev/null \
  && ok "iptsd running (touch + pen)" \
  || fail "iptsd not running — touchscreen and pen will not work"

has surface && ok "surface-control present ($(surface --version 2>/dev/null | head -1))" \
  || fail "surface-control missing ('surface' binary)"

inst=$(dpkg-query -W -f='${Version}' linux-image-surface 2>/dev/null)
if [ -n "$inst" ] && [ "$r" != "$inst" ] && [ "${inst}" != "${r#*-}" ]; then
  advisory "linux-image-surface is $inst but you are running $r — reboot to pick up the new kernel"
fi

if has surface; then
  dg=$(surface dgpu id 2>&1 | head -1)
  case "$dg" in
    Error:*) advisory "surface dgpu id: $dg  (see module 95)" ;;
    *)       ok "discrete GPU reported by firmware: $dg" ;;
  esac
fi

systemctl is-failed --quiet surface-dtx-daemon.service 2>/dev/null \
  && advisory "surface-dtx-daemon is failed ('Failed to access DTX device'): the DTX node is absent. Harmless here, noisy in the log."

finish
