#!/bin/bash
# Stop the camera bridge when no application has used the camera for 2 minutes.
# The gst producer itself holds /dev/video42 open, so any other pid counts as
# a real consumer.
SERVICE=surface-camera-front.service
DEV=/dev/video42
STATE="${XDG_RUNTIME_DIR:-/tmp}/surface-cam-bridge.idle"

if ! systemctl --user is-active --quiet "$SERVICE"; then
    rm -f "$STATE"
    exit 0
fi

PRODUCER=$(systemctl --user show -p MainPID --value "$SERVICE" 2>/dev/null)
[ -z "$PRODUCER" ] && exit 0

CONSUMER=0
for pid in $(fuser "$DEV" 2>/dev/null | tr -s ' ' '\n' | grep -E '^[0-9]+$'); do
    [ "$pid" != "$PRODUCER" ] && CONSUMER=1
done

if [ "$CONSUMER" = "1" ]; then
    rm -f "$STATE"
    exit 0
fi

COUNT=$(cat "$STATE" 2>/dev/null || echo 0)
COUNT=$((COUNT + 1))
echo "$COUNT" > "$STATE"

if [ "$COUNT" -ge 2 ]; then
    systemctl --user stop "$SERVICE"
    rm -f "$STATE"
    notify-send -i camera-web "Camera bridge stopped" "No app used the camera for 2 minutes." 2>/dev/null || true
fi
