#!/usr/bin/env bash
# Module 90 — Bluetooth audio arrangement.
. "$(dirname "$0")/_lib.sh"
echo "== 90-bluetooth-audio"

systemctl is-active --quiet bluetooth && ok "bluetooth.service active" || fail "bluetooth not active"
has bluetoothctl && ok "bluez tools present ($(bluetoothctl --version 2>/dev/null | head -1))" || fail "bluez missing"
has wpctl && ok "wireplumber tools present" || fail "wpctl missing (PipeWire not the sound server?)"

# A2DP-only is the intended arrangement on the Marvell 88W8897.
prof=$(wpctl status 2>/dev/null | grep -c 'bluez')
if [ "$prof" -eq 0 ]; then
  advisory "no Bluetooth audio device connected right now — nothing to check"
else
  info "Bluetooth device present; confirm card profile is a2dp-sink, never headset-head-unit:"
  info "  pactl-free check: pw-dump | grep -A3 bluez_card"
fi

finish
