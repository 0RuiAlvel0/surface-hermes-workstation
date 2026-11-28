# Web apps as native-looking windows

Each app runs in Chrome/Chromium **app mode**: a real browser engine, but a
chromeless window (no tabs, no address bar), its own private profile, its own
WM_CLASS, its own dock icon and its own entry in the app grid.

## Files

| what | where |
|---|---|
| launcher | `~/.local/bin/webapp` |
| window find/focus helper | `~/.local/bin/webapp_win.py` |
| per-app config | `~/.config/webapps/<name>.conf` |
| per-app Chrome profile | `~/.local/share/webapps/<name>/profile/` |
| app-grid entry | `~/.local/share/applications/webapp-<name>.desktop` |
| icon | `~/.local/share/icons/hicolor/256x256/apps/webapp-<name>.png` |

## Commands

    webapp word           # focus Word if open, otherwise launch it
    webapp excel          # same for Excel
    webapp onenote        # same for OneNote
    webapp x              # same for X (x.com)
    webapp --new word     # force a second window
    webapp --list         # show configured apps

## Keyboard shortcut

- **Super+W** → Word
- **Super+E** → Excel
- **Super+O** → OneNote
- **Super+G** → Gemini
- **Super+X** → X (x.com)

Both are GNOME custom shortcuts (Settings → Keyboard → View and Customize
Shortcuts → Custom Shortcuts) running `~/.local/bin/webapp <name>`
(dconf paths `.../custom-keybindings/{word,excel,onenote}/`), so the launcher's
focus-or-launch logic makes each key behave like Windows' "bring the app up".

Note: `<Super>o` was GNOME's "lock screen orientation" shortcut; it was removed
from `org.gnome.settings-daemon.plugins.media-keys rotate-video-lock-static`
(now `['XF86RotationLockToggle']` only) to free the key. Re-add `'<Super>o'`
there to undo.

If a newly added binding does not respond, check
`journalctl --user | grep 'Failed to grab accelerator'`: a `custom:/...` line
means another client holds that key. Removing the competing binding only frees
the key after gnome-settings-daemon re-registers; force that with
`systemctl --user start org.gnome.SettingsDaemon.MediaKeys.target` (the service
itself refuses manual start/stop).

Add more the same way: new `.conf`, new `.desktop`, new keybinding path with
`binding '<Super>x'` and `command '~/.local/bin/webapp <name>'`,
then append the path to the `custom-keybindings` list.


## Native apps

Not everything needs a browser. `~/.local/bin/focus-or-run <wm-class> <command>`
raises the window whose WM_CLASS class part matches, or runs the command if no
such window exists — the same focus-or-launch behaviour as `webapp`.

- **Super+V** → VS Code
  (command: `focus-or-run com.microsoft.VSCode /usr/share/code/code`)

`<Super>v` was GNOME's `toggle-message-tray`; only that accelerator was removed,
so the notification/calendar panel still opens with **Super+M**. Note that
`org.gnome.shell.keybindings` are grabbed by gnome-shell, not gsd: a settings
change releases/regrabs live, but the shell can drop the whole action on the way
— if the remaining key stops working, set the key to `[]` and then back to the
wanted value to force a re-read.

## Adding another app (e.g. Excel)

1. `~/.config/webapps/excel.conf`:

       URL=https://excel.cloud.microsoft/
       LABEL=Excel
       CLASS=excel

2. Copy `~/.local/share/applications/webapp-word.desktop` to
   `webapp-excel.desktop`, replace `word` → `excel`, `Word` → `Excel` and
   `webapp-word` → `webapp-excel` (the icon name).
3. Grab the icon:
   `https://res.cdn.office.net/files/fabric-cdn-prod_20251117.001/assets/brand-icons/product/png/excel_48x3.png`
   → resize to 256x256 → `~/.local/share/icons/hicolor/256x256/apps/webapp-excel.png`
4. `update-desktop-database ~/.local/share/applications`
   and `gtk-update-icon-cache -f -t ~/.local/share/icons/hicolor`

## Same-window links inside an app window (`same-window` extension)

A `--app` window has no tab strip, so `target="_blank"` and `window.open()` make
Chrome spawn a **full browser window** (tabs + address bar) instead of staying in
the app. For OneNote that happened every time you opened a notebook from the
notebook list.

Fix: `~/.local/share/webapps/extensions/same-window/` (MV3, content script in the
page's MAIN world at `document_start`) is installed **in the OneNote profile
only**:

| gesture | result |
|---|---|
| notebook card / `window.open()` / `<a target=_blank>` | navigates the same window |
| `Alt+Left` / `Alt+Right`, mouse buttons 4/5 | back / forward (app windows have no back button) |
| Ctrl / Cmd / Shift + click | untouched → Chrome opens a real second window |
| `login.microsoftonline.com` etc. | left as a real popup so sign-in still works |

Install it once in any other app profile with

    chrome --user-data-dir=$HOME/.local/share/webapps/<app>/profile chrome://extensions/

→ *Developer mode* → **Load unpacked** → that folder. Why not a flag: Chrome 137+
ignores `--load-extension` in branded builds, and CDP `Extensions.loadUnpacked`
loads for that session only (dropped on restart), so a one-time unpacked install
is the durable route. Chrome remembers it in the profile; no launch flags, and it
cannot affect normal browsing or the Word/Excel profiles.

## Notes

- **`CLASS` must not be a short/common token.** `focus_window` → the shell
  extension's `Activate()` falls back to a loose substring match
  (`id.includes(target) || target.includes(id)`). `CLASS=x` therefore matched
  `firefox_firefox` (contains "x") and Super+X raised Firefox instead of
  launching X, silently. Use the site's host (`CLASS=x.com`): Chrome's native
  Wayland app-id is `chrome-<host>__<path>-Default`
  (here `chrome-x.com__-Default`), so the host is the substring that makes the
  focus call resolve. For the dock icon/app-grid name on Wayland set
  `StartupWMClass` to that full app-id, not to `CLASS`.

- **Wayland**: Chrome 150+ runs as a native Wayland client, so app windows have no
  X11 window and `webapp_win.py find|focus` (X11/EWMH) cannot see them. The
  launcher therefore calls `~/.local/bin/focus_window`, which tries X11 first and
  then the **Webapp Focus** shell extension
  (`~/.local/share/gnome-shell/extensions/webapp-focus@<user>/`) over DBus:
  `org.gnome.Shell` → `/org/gnome/Shell/WebappFocus` →
  `org.gnome.WebappFocus.Activate(<wm_class>)`. Only the compositor can raise a
  Wayland window, hence the extension. A shell extension can only be *loaded* at
  shell start, so after installing/updating it you need one log out / log in; until
  then `focus_window` fails and a new window is opened as before. Inspect what the
  extension sees with
  `gdbus call --session --dest org.gnome.Shell --object-path /org/gnome/Shell/WebappFocus --method org.gnome.WebappFocus.List`
  (exact `--class` value must appear as the wm_class/app-id).
- Each app has its own profile, so you sign in to the site once per app
  (cookies persist in that app's profile afterwards). This also means one
  app's session cannot touch another's.
- The window title is the page title (Chrome behaviour in app mode). On the
  landing page that is the site's marketing title; once a document is open it
  becomes the document name.
- The Chrome binary currently lives in
  `~/.local/opt/google-chrome/opt/google/chrome/google-chrome` (unpacked .deb,
  no root needed, no automatic updates). If Chrome is ever installed
  system-wide, the launcher picks `/usr/bin/google-chrome` up automatically.
- `webapp_win.py find|focus <class>` talks to X11 through ctypes, so no
  `wmctrl`/`xdotool` is required.
