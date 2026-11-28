#!/usr/bin/env bash
# Module 50 — Super-key app map.
. "$(dirname "$0")/_lib.sh"
echo "== 50-shortcuts-webapps"

GS="org.gnome.settings-daemon.plugins.media-keys"
list=$(gsettings get $GS custom-keybindings 2>/dev/null)
for name in guake-toggle word excel onenote vscode spotify surface-camera tailscale gemini x; do
  echo "$list" | grep -q "/custom-keybindings/$name/" \
    && ok "binding '$name' registered" || fail "binding '$name' missing"
done

for cmd in webapp focus-or-run focus_window; do
  has "$cmd" && ok "$cmd on PATH" || fail "$cmd not on PATH (scripts/)"
done

n=$(ls "${XDG_CONFIG_HOME:-$HOME/.config}/webapps/"*.conf 2>/dev/null | wc -l)
[ "$n" -ge 4 ] && ok "$n webapp definitions" || fail "only $n webapp .conf files"

rc="${XDG_CONFIG_HOME:-$HOME/.config}/webapps/x.conf"
[ -f "$rc" ] && grep -q '^URL=' "$rc" && ok "x.conf has a URL" || advisory "x.conf missing — Super+X will do nothing"

finish
