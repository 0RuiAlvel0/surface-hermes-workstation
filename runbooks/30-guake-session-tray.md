# 30 — Summoning the agent: Guake, tray, crash indicator

**Goal:** press one chord from anywhere and get a terminal with the agent in it; and know
at a glance whether the agent is working, waiting on you, or broken.
**Time:** 25 min.

## Why Guake

A drop-down terminal is the cheapest possible "summon" UI: it slides over whatever you are
doing, keeps its scrollback, and costs no window management. Bound to `Super+Enter` it
becomes the agent's front door.

## Do

1. **Install Guake.**

```bash
sudo apt install -y guake
guake --show 2>/dev/null || (guake & sleep 2)
```

In *Preferences → General*: enable **open on startup** (so the hotkey works before you have
ever launched it by hand), and note **restore tabs on startup** — the hook below deals with
that.

2. **The startup hook** (`scripts/guake_startup.sh`) — read this before copying, it has a
trap:

> Guake runs the startup script as a **detached subprocess with stdin/stdout/stderr
> closed**. A bare `exec hermes --tui` therefore dies instantly and shows up as
> `<defunct>`. The script instead waits for Guake's D-Bus remote control to come up and
> asks Guake to type the command into a tab, so the TUI gets a real TTY. It also uses the
> **absolute** path to `hermes`, because Guake's environment does not include
> `~/.local/bin`.

It also trims restored tabs down to one **on the first Guake start of each boot only**,
then leaves later restarts alone — the reset boundary is the boot id.

Wire it up:

```bash
gsettings set guake.general startup-script "$HOME/.local/share/hermes/scripts/guake_startup.sh"
```

Note the schema is `guake.general`, **not** `org.guake.general`. The latter is the dconf
*path*; using it as a schema id silently returns nothing, and a verify script written that
way will always "fail" on a working machine.

3. **Install the two tray indicators.**

- `scripts/hermes-session-tray.py` → `hermes-session-tray.service`
  States: **working** (spinning), **needs attention** (red, fed by the plugin hook from
  module 20), **idle** (grey, always visible), **gateway down** (error). Left-click focuses
  Guake; right-click opens a menu.
- `scripts/crash_tray.py` → `hermes-crash-tray.service`
  Polls the crash inbox every interval. Red `!` when there are unreviewed crash reports,
  green check when clean.

4. **Keep them alive.** Tray icons vanish at logout because both units are
`PartOf=graphical-session.target` and nothing re-fires that target afterwards. Hence
`hermes-tray-watchdog.timer`, which restarts anything missing every two minutes.

5. **Spool crashes into the inbox** so the tray has something to report. `watch_apport.sh`
uses `inotifywait` on `/var/crash` and hands each new file to `handle_crash.sh`.

```bash
./install.sh --module 30
systemctl --user enable --now hermes-session-tray.service hermes-crash-tray.service
systemctl --user enable --now hermes-apport-watcher.service
systemctl --user enable --now hermes-tray-watchdog.timer
```

6. **Bind the summon chord** — module 50 does the whole map; this is the one line:

```bash
gsettings set org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/guake-toggle/ name 'Toggle Guake'
gsettings set org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/guake-toggle/ binding '<Super>Return'
gsettings set org.gnome.settings-daemon.plugins.media-keys.custom-keybinding:/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/guake-toggle/ command 'guake-toggle'
```

## Verify

```bash
./verify/30-guake-session-tray.sh
```

Expect: startup hook non-empty, both tray units active, watchdog timer enabled, the summon
chord registered. Then the honest test: press `Super+Enter` from a browser and confirm a
terminal appears **with the agent already running in it** — not an empty prompt.

## Rollback

```bash
systemctl --user disable --now hermes-session-tray.service hermes-crash-tray.service
systemctl --user disable --now hermes-tray-watchdog.timer hermes-apport-watcher.service
gsettings reset guake.general startup-script
```

## Notes

- The tray registers with SNI using `conn.get_unique_name()` and no well-known bus name.
  Registering a well-known name makes appindicator's scanner and our own registration
  disagree, and you get **two** identical icons. Leave it alone.
- One instance only: both scripts take a runtime `flock`.
- Icon names are empirical on Yaru: `emblem-ok`, `emblem-checkmark` and `checkbox-checked`
  do not resolve and render as a broken image. `emblem-default`, `emblem-important`,
  `emblem-synchronizing`, `emblem-documents` and `dialog-error` do.
- **This is the piece that makes the rest maintainable.** A camera bridge that died, an
  agent waiting on an answer, a crash from three days ago — all visible without opening a
  log. It is also how the sleep bug in module 95 was finally pinned down.

---

[← 20 · Hermes](20-hermes.md) · [All modules](../docs/README.md) · [40 · Keyboard mouse →](40-keyboard-mouse.md)
<!-- module-nav -->
