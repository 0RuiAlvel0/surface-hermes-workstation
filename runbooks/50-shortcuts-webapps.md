# 50 — One key per app: the Super map

**Goal:** `Super+<letter>` brings the app up — focusing the existing window if it is open,
launching it if it is not. Web apps get their own chromeless window, so Gmail or Word feels
like a native application rather than a tab.
**Time:** 20 min.

## The rules this follows

- **One chord, no modifiers beyond Super.** It has to be reachable without looking.
- **Focus, don't relaunch.** Pressing `Super+V` with VS Code already open should raise it,
  not start a second copy. That is `focus-or-run`, not `exec`.
- **Letters map to the thing, not the app.** `X` is x.com, `W` is Word, `G` is Gemini.

## Do

1. **Install the three helper scripts.**

```bash
./install.sh --module 50     # webapp, focus-or-run, focus_window -> ~/.local/bin
```

- `focus_window <wm-class>` raises a window by `WM_CLASS` and exits 1 if none matched.
- `focus-or-run <wm-class> <command>` is the shortcut target: focus if possible, otherwise
  `exec` the command.
- `webapp <name>` launches a site as a standalone Chrome/Chromium window with a stable
  `WM_CLASS`, and focuses it if it is already open.

2. **Define the web apps.** One `.conf` per app in `~/.config/webapps/`:

```ini
# ~/.config/webapps/x.conf
URL=https://x.com
LABEL=X
CLASS=x
```

The generated `.desktop` file must set `StartupWMClass` to the same `CLASS`, otherwise
`focus_window` cannot find the window it just launched and you get a new window every
keypress. `webapp` writes that file for you; if you hand-write a `.desktop`, copy the
`StartupWMClass` exactly.

3. **Register the bindings.** These live under
`org.gnome.settings-daemon.plugins.media-keys`, one custom keybinding each. A loop is the
only sane way to write them:

```bash
GS=org.gnome.settings-daemon.plugins.media-keys
BASE=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings

bind() {  # bind <slot> <chord> <name> <command>
  local p="$BASE/$1/"
  gsettings set $GS.custom-keybinding:$p name "$3"
  gsettings set $GS.custom-keybinding:$p binding "$2"
  gsettings set $GS.custom-keybinding:$p command "$4"
}

bind guake-toggle '<Super>Return' 'Toggle Guake'        'guake-toggle'
bind x           '<Super>x'       'X'                    "$HOME/.local/bin/webapp x"
bind vscode      '<Super>v'       'VS Code'              "$HOME/.local/bin/focus-or-run com.microsoft.VSCode /usr/share/code/code"
bind gemini      '<Super>g'       'Gemini'               "$HOME/.local/bin/webapp gemini"
bind word        '<Super>w'       'Word (web)'           "$HOME/.local/bin/webapp word"
bind excel       '<Super>e'       'Excel (web)'          "$HOME/.local/bin/webapp excel"
bind onenote     '<Super>o'       'OneNote (web)'        "$HOME/.local/bin/webapp onenote"
bind spotify     '<Super>s'       'Spotify'              '/snap/bin/spotify'
bind tailscale   '<Super>t'       'Tailscale'            'gtk-launch tailscale-switch'
bind surface-camera '<Super>c'    'Surface camera bridge' "$HOME/.local/bin/surface-cam-toggle.sh"
```

4. **Register the list with the shell** — a binding that exists but is not listed is inert:

```bash
cur=$(gsettings get $GS custom-keybindings)
# append each $BASE/<slot>/ that is not already in $cur, then:
gsettings set $GS custom-keybindings "$new_list"
```

`config/keybindings.sh` in this repo does that idempotently; `./install.sh --module 50`
runs it.

5. **Check for collisions.** `scripts/shortcuts` prints every shortcut this desktop
actually has, including Guake's own global grabs:

```bash
shortcuts -a
```

Use it before adding an eleventh binding. Two things grabbing `Super+S` is a five-minute
mystery you do not need.

## Verify

```bash
./verify/50-shortcuts-webapps.sh
```

Expect all ten slots registered, `webapp` / `focus-or-run` / `focus_window` on PATH, at
least four webapp definitions, and `x.conf` with a `URL=`.

Then the real test: open Word with `Super+W`, press it again, and confirm the window is
*raised* rather than duplicated.

## Rollback

```bash
gsettings reset org.gnome.settings-daemon.plugins.media-keys custom-keybindings
```

## Notes

- Chrome/Chromium must exist for the web apps. Firefox can do it with `--kiosk` and a
  separate profile, but the `WM_CLASS` story is messier — Chrome's `--app=` window already
  has a stable class.
- Some sites refuse to log in inside an app window (`--app=` has no browser chrome). Those
  are better as a normal tab.
- `Super+C` for the camera is a privacy control, not a launch key: it starts and stops the
  bridge (module 80) so the sensor does not run while idle.

---

[← 40 · Keyboard mouse](40-keyboard-mouse.md) · [All modules](../docs/README.md) · [60 · Tailscale →](60-tailscale.md)
<!-- module-nav -->
