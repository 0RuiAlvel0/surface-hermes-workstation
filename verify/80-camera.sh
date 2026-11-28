#!/usr/bin/env bash
# Module 80 — Surface IPU3 camera bridge.
. "$(dirname "$0")/_lib.sh"
echo "== 80-camera"

if ! is_surface; then
  advisory "not a Surface — module skipped by design"; finish; exit $?
fi

[ -f /etc/modprobe.d/v4l2loopback.conf ] && ok "v4l2loopback options file present" \
  || fail "no /etc/modprobe.d/v4l2loopback.conf"
grep -q 'card_label=SurfaceFrontCamera' /etc/modprobe.d/v4l2loopback.conf 2>/dev/null \
  && ok "front camera labelled SurfaceFrontCamera" || advisory "front camera label missing"
[ -f /etc/modules-load.d/v4l2loopback.conf ] && ok "module loads at boot" \
  || fail "module not in modules-load.d — bridge fails after reboot"

has cam && ok "libcamera 'cam' present (sensors visible to the ISP)" \
  || advisory "libcamera-tools not installed; cannot confirm the IPU3 sensors"
has gst-launch-1.0 && ok "gstreamer CLI present" || fail "gst-launch-1.0 missing"

for s in surface-cam-toggle.sh surface-cam-idle-check.sh; do
  has "$s" && ok "$s installed" || fail "$s not on PATH"
done

unit_exists surface-camera-idle.timer \
  && { systemctl --user is-enabled --quiet surface-camera-idle.timer \
        && ok "idle-off timer enabled" || fail "idle timer not enabled"; } \
  || fail "idle timer not installed"

grep -q 'media.webrtc.camera.allow-pipewire' "$HOME"/.mozilla/firefox/*/user.js 2>/dev/null \
  && ok "Firefox pinned to direct /dev/video access" \
  || advisory "Firefox may still use the broken PipeWire camera portal (see runbook 80)"

finish
