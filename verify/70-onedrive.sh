#!/usr/bin/env bash
# Module 70 — OneDrive via rclone VFS.
. "$(dirname "$0")/_lib.sh"
echo "== 70-onedrive"

has rclone && ok "rclone present ($(rclone version 2>/dev/null | head -1 | awk '{print $2}'))" \
  || fail "rclone not installed"

cfg="${XDG_CONFIG_HOME:-$HOME/.config}/rclone/rclone.conf"
if [ -f "$cfg" ]; then
  ok "rclone.conf present"
  head -3 "$cfg" | grep -q 'RCLONE_ENCRYPT_V0' \
    && ok "config is encrypted at rest" \
    || advisory "rclone.conf is plaintext — token is readable by anything running as you"
  [ "$(stat -c %a "$cfg" 2>/dev/null)" = "600" ] && ok "config mode 600" \
    || advisory "config mode is $(stat -c %a "$cfg" 2>/dev/null), expected 600"
else
  fail "no rclone.conf at $cfg"
fi

unit_exists onedrive-mount.service \
  && { unit_active onedrive-mount.service && ok "mount unit active" || fail "mount unit not active"; } \
  || fail "onedrive-mount.service not installed"

mountpoint -q "$HOME/OneDrive" && ok "~/OneDrive is a mountpoint" || fail "~/OneDrive not mounted"

secret-tool lookup service rclone purpose config-encryption >/dev/null 2>&1 \
  && ok "config password in keyring" \
  || advisory "no keyring entry (service=rclone purpose=config-encryption)"

finish
