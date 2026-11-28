#!/bin/bash
# Toggle the Surface Book front camera bridge.
# The bridge is normally off; start it before a call, and it stops itself
# a couple of minutes after the last application releases the camera.
SERVICE=surface-camera-front.service

if systemctl --user is-active --quiet "$SERVICE"; then
    systemctl --user stop "$SERVICE"
    notify-send -i camera-web "Camera bridge stopped" "The virtual camera is no longer available to apps." 2>/dev/null || true
else
    systemctl --user start "$SERVICE"
    if systemctl --user is-active --quiet "$SERVICE"; then
        notify-send -i camera-web "Camera bridge started" "SurfaceFrontCamera is available. Stops 2 min after the last app releases it." 2>/dev/null || true
    else
        notify-send -i dialog-error "Camera bridge failed" "Check: journalctl --user -u $SERVICE" 2>/dev/null || true
    fi
fi
