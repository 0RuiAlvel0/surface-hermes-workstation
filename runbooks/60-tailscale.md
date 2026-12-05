# 60 — Tailscale: the network, plus a control panel that doesn't need a terminal

**Goal:** the machine joins your tailnet, shows its state in the tray, and can be
connected / disconnected / exit-noded from a small GTK window bound to `Super+T`.
**Time:** 20 min.

## Why a separate control panel

The `tailscale` CLI needs root for most state changes. That is fine once, and miserable as
a daily action: every toggle becomes `sudo tailscale …` in a terminal you had to summon
first. Two fixes are layered here, and the first one is the one that matters:

1. **Give your user operator rights.** This is the clean fix:

```bash
sudo tailscale set --operator=$USER
tailscale status        # now works unprivileged
```

2. **For everything else, an askpass helper.** `scripts/tailscale-switch.py` tries each
   action unprivileged first; if the daemon refuses, it re-runs through `sudo -A`, which
   pops a password dialog via `scripts/tailscale-askpass` (zenity → sudo). The password goes
   from zenity to sudo; the Python process never sees it.

With operator rights set, the dialog rarely appears. Keep the helper anyway — it is what
makes the panel work on a fresh machine before you have remembered step 1.

## Do

1. **Install and join.**

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
tailscale status
```

2. **Give yourself operator rights** (above), then verify:

```bash
sudo tailscale set --operator=$USER
tailscale status --json | head -3
```

3. **Install the tray.**

```bash
./install.sh --module 60      # tailscale-switch.py, tailscale-askpass, ts-path-check, systray unit
systemctl --user enable --now tailscale-systray.service
```

The unit is `After=graphical-session.target` and `PartOf=graphical-session.target` for the
same reason the Hermes trays are (module 30): a tray belongs to a session, not to the boot.
`StartLimitIntervalSec=0` keeps it restarting through a session that comes and goes.

4. **Install the GTK panel** at `~/.local/share/applications/tailscale-switch.desktop`
(so `gtk-launch tailscale-switch` works, which is what the `Super+T` binding calls). The
script is `scripts/tailscale-switch.py`; the `.desktop` file only needs `Exec` and a
`StartupWMClass`.

5. **Bind `Super+T`** — see module 50 (`bind tailscale '<Super>t' 'Tailscale' 'gtk-launch tailscale-switch'`).

6. **Diagnose a hostile network.** `scripts/ts-path-check` answers "can this network even
   reach Tailscale's control plane?" before you start reinstalling things:

```bash
ts-path-check
```

It resolves `controlplane.tailscale.com`, tries a real TLS handshake against up to three
addresses, and if that fails, distinguishes:
- **TCP 443 opens, TLS handshake dropped** → TLS-SNI filtering on the network. Not your
  config.
- **TCP 443 never opens** → IP/route block or a dead uplink.

That distinction has saved an entire debugging session more than once: a hotel or corporate
network that silently drops the SNI looks exactly like "Tailscale is broken".

## Verify

```bash
./verify/60-tailscale.sh
```

Expect: CLI present, `tailscaled` active, tray active, backend state `Running`,
`ts-path-check` installed. Advisory on `tailscale-switch` means the panel binary is not on
PATH yet — `Super+T` would do nothing.

## Rollback

```bash
systemctl --user disable --now tailscale-systray.service
sudo tailscale down && sudo tailscale logout
```

## Notes

- **Never put an exit node on by default on a laptop.** Every byte leaves through it,
  including the ones you assumed were local.
- The tray shows the tailnet's own DNS name for the machine. That is not a secret, but it
  does identify your tailnet — redact it before pasting screenshots into a blog post.
- If `tailscale status` hangs, it is almost always DNS: check `resolvectl status` before
  anything else.

---

[← 50 · Super map](50-shortcuts-webapps.md) · [All modules](../docs/README.md) · [70 · OneDrive →](70-onedrive.md)
<!-- module-nav -->
