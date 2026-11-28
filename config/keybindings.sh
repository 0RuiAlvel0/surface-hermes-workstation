#!/usr/bin/env bash
# keybindings.sh — register the Super-key app map, idempotently.
#
# Two things must both be true for a custom keybinding to work in GNOME:
#   1. the gsettings keys for /custom-keybindings/<slot>/ are set
#   2. <slot> is listed in the master `custom-keybindings` array
# A binding that exists but is not listed is inert — it shows in dconf and does
# nothing. This script always fixes (2), because that is the failure people hit.
#
# Safe to re-run. Never removes bindings you added by hand.
set -euo pipefail

GS=org.gnome.settings-daemon.plugins.media-keys
BASE=/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings
BIN="${XDG_BIN_HOME:-$HOME/.local/bin}"

bind() { # bind <slot> <chord> <name> <command>
  local p="$BASE/$1/"
  gsettings set "$GS.custom-keybinding:$p" name "$3"
  gsettings set "$GS.custom-keybinding:$p" binding "$2"
  gsettings set "$GS.custom-keybinding:$p" command "$4"
  printf '  %-14s %-16s %s\n' "$1" "$2" "$3"
}

bind guake-toggle   '<Super>Return' 'Toggle Guake'          'guake-toggle'
bind x              '<Super>x'      'X'                     "$BIN/webapp x"
bind vscode         '<Super>v'      'VS Code'               "$BIN/focus-or-run com.microsoft.VSCode /usr/share/code/code"
bind gemini         '<Super>g'      'Gemini'                "$BIN/webapp gemini"
bind word           '<Super>w'      'Word (web)'            "$BIN/webapp word"
bind excel          '<Super>e'      'Excel (web)'           "$BIN/webapp excel"
bind onenote        '<Super>o'      'OneNote (web)'         "$BIN/webapp onenote"
bind spotify        '<Super>s'      'Spotify'               '/snap/bin/spotify'
bind tailscale      '<Super>t'      'Tailscale'             'gtk-launch tailscale-switch'
bind surface-camera '<Super>c'      'Surface camera bridge' "$BIN/surface-cam-toggle"

# --- register the slots in the master array -------------------------------
current=$(gsettings get $GS custom-keybindings)
# Turn "['/a/', '/b/']" into a newline list; keep anything already there.
mapfile -t have < <(printf '%s' "$current" | tr -d "[]' " | tr ',' '\n' | sed '/^$/d')

slots=(guake-toggle x vscode gemini word excel onenote spotify tailscale surface-camera)
for s in "${slots[@]}"; do
  want="$BASE/$s/"
  found=0
  for h in "${have[@]:-}"; do [ "$h" = "$want" ] && found=1 && break; done
  [ $found -eq 0 ] && have+=("$want")
done

# Rebuild the array literal.
printf -v new "["
first=1
for h in "${have[@]}"; do
  [ -z "$h" ] && continue
  [ $first -eq 0 ] && new+=", "
  new+="'$h'"
  first=0
done
new+="]"

if [ "$new" != "$current" ]; then
  gsettings set $GS custom-keybindings "$new"
  echo "  master array updated"
else
  echo "  master array already current"
fi

echo "done. Check for collisions with: shortcuts -a"
