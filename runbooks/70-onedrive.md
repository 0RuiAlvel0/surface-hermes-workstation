# 70 — OneDrive as a normal folder

**Goal:** `~/OneDrive` behaves like a local directory in every app's file picker, with
files pulled on demand, and the OAuth token encrypted at rest.
**Time:** 30 min.

## What this is (and is not)

It is an **rclone VFS mount**: OneDrive appears as a FUSE filesystem. Files show up
immediately from metadata; contents download when opened and are cached locally. There is
no kernel driver and no Microsoft client — which matters, because the official client does
not exist on Linux.

The trade-offs, stated up front:
- Writes go through a cache and are uploaded asynchronously. A file "saved" is not
  necessarily uploaded; `rclone` retries, but a hard power cut can lose an un-uploaded file.
- No Files-app status badges and no Windows-style "free up space" button. The cache is
  managed by size and age instead.
- Personal Vault cannot be mounted (it needs a second factor on every access) — it is
  excluded.

## Do

1. **Install rclone.**

```bash
curl https://rclone.org/install.sh | sudo bash
rclone version
```

2. **Create the remote interactively** — this is the one step that needs a browser:

```bash
rclone config
#   n) new remote
#   name> onedrive
#   type> onedrive          (find it in the list, do not guess)
#   client_id>              (blank: use rclone's own app registration)
#   client_secret>          (blank)
#   config_type> national cloud / default
#   edit advanced config> n
#   use web browser to authenticate> y
#   (log in, approve, paste the result back if asked)
#   personal or business account> ...  choose yours
#   y) yes, this is OK
#   q) quit
```

3. **Encrypt the config.** The config contains a refresh token that grants access to the
   whole drive. Leaving it as plaintext in `~/.config/rclone/rclone.conf` means any process
   running as you can read it.

```bash
rclone config encryption set
# choose a password; rclone rewrites the file as RCLONE_ENCRYPT_V0
chmod 600 ~/.config/rclone/rclone.conf
```

4. **Put the password in the login keyring**, not in the unit file:

```bash
secret-tool store --label='rclone config' service rclone purpose config-encryption
secret-tool lookup service rclone purpose config-encryption   # must echo it back
```

This is the piece that keeps the password out of `systemd` unit files, shell history, and
process listings. The unit passes `--password-command="secret-tool lookup …"` so rclone asks
the keyring at start.

5. **Mount it as a user service.** See `systemd/onedrive-mount.service` in this repo. The
three settings that matter:

```ini
--vfs-cache-mode full          # required for random writes; "writes" mode is faster but
                               # breaks apps that rewrite a file in place
--vfs-cache-max-size 20G       # a hard cap, or the cache eats your disk
--exclude "/Personal Vault/**" # cannot be mounted
```

plus:

```ini
StartLimitIntervalSec=0
Restart=always
RestartSec=15
```

Those are not defensive noise. At login the keyring may still be locked; the first start
fails with *"couldn't decrypt"*, and without `StartLimitIntervalSec=0` systemd gives up
after a few tries and the mount never appears. With it, rclone keeps retrying until PAM
unlocks the keyring seconds later.

```bash
./install.sh --module 70
systemctl --user enable --now onedrive-mount.service
```

## Verify

```bash
./verify/70-onedrive.sh
```

Expect: rclone present, config encrypted and mode 600, unit active, `~/OneDrive` is a
mountpoint, keyring entry found.

The functional test that actually proves it:

```bash
echo hello > ~/OneDrive/.mount-test && ls -l ~/OneDrive/.mount-test && rm ~/OneDrive/.mount-test
```

## Rollback

```bash
systemctl --user disable --now onedrive-mount.service
fusermount3 -uz ~/OneDrive
```

## Notes

- `--dir-cache-time 1h` plus `--poll-interval 15s` is the balance point: polling keeps
  remote changes visible without hammering the API. Shorten the poll interval only if you
  routinely edit the same files on two machines.
- If the mount is empty but `rclone lsd onedrive:` works, the problem is the mount, not the
  auth. If `rclone lsd` also fails, it is the token — re-run `rclone config reconnect onedrive:`.
- Check the log before guessing: `~/.cache/rclone/onedrive-mount.log`.
- **Permissions are not encryption.** Mode 600 stops other users, not other processes
  running as you. That is exactly why the config is encrypted and the password lives in the
  keyring — and why the keyring password is the only thing standing between a piece of
  malware running as you and your whole drive.

---

[← 60 · Tailscale](60-tailscale.md) · [All modules](../docs/README.md) · [80 · Camera →](80-camera.md)
<!-- module-nav -->
