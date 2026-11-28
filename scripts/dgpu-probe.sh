#!/usr/bin/env bash
# Probe whether the Surface Book base has a discrete NVIDIA GPU.
# Powers the base GPU on via the Surface dGPU switch, rescans PCIe,
# reports what appeared, then switches it back off.
set -u

SW=/sys/devices/platform/MSHW0041:00/dgpu_power
RP=/sys/bus/pci/devices/0000:00:1c.0

echo "== before =="
lspci -nn | grep -Ei 'vga|3d|display' | sed 's/^/  /'
echo "  slot4 card present: $(cat /sys/bus/pci/slots/4/adapter)  link width: $(cat $RP/current_link_width)"
echo

sudo sh -c "
  echo 1 > $SW || { echo 'switch write failed'; exit 1; }
  sleep 4
  echo 1 > /sys/bus/pci/rescan
  sleep 3
" || { echo "need sudo to touch $SW"; exit 1; }

echo "== after powering the dGPU switch on =="
lspci -nn | grep -Ei 'vga|3d|display' | sed 's/^/  /'
echo "  slot4 card present: $(cat /sys/bus/pci/slots/4/adapter)  link width: $(cat $RP/current_link_width)"
echo
echo "== verdict =="
if lspci -nn | grep -qi '10de:'; then
  echo "  DISCRETE GPU PRESENT:"
  lspci -nn | grep -i '10de:'
else
  echo "  no NVIDIA device appeared -> base has no dGPU (or it is dead)"
fi
echo
echo "== restoring switch to off =="
# nouveau/driver must release the device first or the 0-write is accepted
# but the link stays up (~1-2 W wasted).
sudo sh -c "
  [ -e /sys/bus/pci/devices/0000:01:00.0 ] || exit 0
  [ -e /sys/bus/pci/drivers/nouveau/0000:01:00.0 ] && echo 0000:01:00.0 > /sys/bus/pci/drivers/nouveau/unbind
  echo 1 > /sys/bus/pci/devices/0000:01:00.0/remove
  sleep 2
  echo 0 > $SW
" && echo "  switch back to 0"
echo "  card present now: $(cat /sys/bus/pci/slots/4/adapter)"
