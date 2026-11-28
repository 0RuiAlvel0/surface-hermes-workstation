#!/usr/bin/env bash
# Module 95 — the two known limits: dGPU enumeration and session loss on suspend.
# Diagnostic only. Nothing here is fixed by this module.
. "$(dirname "$0")/_lib.sh"
echo "== 95-dgpu-sleep"

echo "-- discrete GPU"
if lspci -nn 2>/dev/null | grep -qi '10de:'; then
  ok "NVIDIA device enumerated: $(lspci -nn | grep -i '10de:' | cut -d: -f3-)"
else
  advisory "no NVIDIA device on the PCI bus (expected on this machine)"
  [ -d /sys/devices/platform/MSHW0041:00 ] \
    && info "dGPU switch node exists: MSHW0041:00/dgpu_power (base attached, card powered off)" \
    || info "no sensor hub dGPU switch node — base may be detached"
  lsmod | grep -q '^nouveau' \
    && info "nouveau IS loaded" \
    || info "nouveau not loaded — nothing claims the device, so the switch stays open"
  info "probe: scripts/dgpu-probe.sh (needs sudo)"
fi

echo "-- suspend"
[ "$(cat /sys/power/mem_sleep 2>/dev/null)" = "[s2idle]" ] \
  && ok "mem_sleep = s2idle (deep/S3 is not offered on this box)" \
  || advisory "mem_sleep = $(cat /sys/power/mem_sleep 2>/dev/null)"

if command -v journalctl >/dev/null; then
  n=$(journalctl -b --no-pager 2>/dev/null | grep -c 'PM: suspend entry')
  info "$n suspend entries this boot"
fi

if ls /var/crash/*gnome-shell*.crash >/dev/null 2>&1; then
  advisory "gnome-shell crash report present: $(ls /var/crash/*gnome-shell*.crash | wc -l)"
  info "symptom: lid close -> gnome-shell SIGSEGV -> session ends -> wake lands on GDM"
else
  advisory "no gnome-shell crash report right now; the failure is intermittent"
fi

finish
