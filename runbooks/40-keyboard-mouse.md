# 40 — Driving the mouse from the keyboard

**Goal:** NeverClick parity — every clickable thing on screen gets a label, one chord per
mouse action, and `w/a/s/d` scrolling without having to enter a separate mode.
**Time:** 30 min. **This is the module people actually want.**

> **State as of 2026-11, before you read on:** the *scroll* half of this module works and is
> used daily. The *click* half works on sparse pages and fails on dense ones — labels miss
> targets that expose nothing to the accessibility tree, and they overlap where targets are
> packed. Do not promise full parity with a Windows hint-clicker; the gaps are
> [BUG-001](../docs/BUGS.md#bug-001) and [BUG-002](../docs/BUGS.md#bug-002).

## The three constraints that shaped the design

1. **Hints must land correctly on a 2× HiDPI Wayland screen.** AT-SPI reports *logical,
   window-relative* extents; a hint overlay drawn in device pixels therefore lands in the
   top-left quadrant of the screen. The fix is neru's **contour** (pixel) detection, which
   yields device-space coordinates: `hints --strategy contour`.
2. **One chord per action, no modifier stack.** `Ctrl+Enter` / `Shift+Enter` / `Alt+Enter`
   for click / double-click / right-click. Three keys maximum, and the chord *is* the
   action — press it, then type the label. No mode, no "now choose a mouse button".
3. **Fine adjustment happens inside the flow.** Discovering a hint is 20 px off only after
   committing is useless. Where the pointer can be nudged, the nudge lives in the same
   interaction, not in a mode you must remember to enter beforehand.

## Do

1. **Install neru** (v1.60.0 on this machine). Take the release binary for your
   architecture from <https://github.com/y3owk1n/neru> and put it at `~/.local/bin/neru`,
   then let neru install its own unit:

```bash
neru --version
neru services install          # writes ~/.config/systemd/user/neru.service
systemctl --user daemon-reload
systemctl --user enable --now neru.service
neru doctor
```

2. **Install the config.**

```bash
./install.sh --module 40      # copies config/neru/*.toml into ~/.config/neru/
systemctl --user restart neru.service
```

3. **Know the chords:**

| Chord | Effect |
|---|---|
| `Ctrl+Enter` | label every clickable target → type label → **left click** |
| `Shift+Enter` | same, **double click** |
| `Alt+Enter` | same, **right click** |
| `Ctrl+Shift+Enter` | 6×6 grid → type one label → pointer moves there and enters **scroll** |
| `Ctrl+Super+Enter` | jump back to the last scroll spot and resume scrolling |
| `Primary+Alt+G` / `+R` / `+B` | grid / recursive grid / bisect navigation |
| `Primary+Alt+S` | scroll mode directly |

In scroll mode: `w/a/s/d` (or `h/j/k/l`) scroll what is under the pointer; `Esc` leaves.

4. **Why the scroll flow is shaped like that.** It mirrors DesktopScroll on Windows:
*pick a spot, then scroll it*. One grid, one label, then `w/a/s/d`. No mode decision
beforehand, because you only discover a bad target after the pointer is already there.
`Ctrl+Super+Enter` exists so returning to a long page does not cost you the trip back.

5. **Scrolling is a wheel, not a page.** `scroll_step = 60` px per keypress, which is two
wheel notches (`neru` sends one notch per 30 px) — the same granularity as a physical
wheel. Hold the key for continuous scroll. A full-page jump is bound to the "full" step for
when you actually want the end of the document.

6. **Avoid `Ctrl+Shift+*` for anything else.** neru's evdev proxy **swallows** a matched
chord — the application never sees it. A neru binding on `Ctrl+Shift+C` silently breaks
terminal copy. Every non-mouse chord here uses `Ctrl+Alt+…` deliberately.

7. **Stop the Caps Lock LED dying on release.** Out of the box the LED lights while the key is
held and goes dark the instant it comes back up, which leaves you typing blind. `input-leds`
registers `::capslock` with the kernel's `kbd-capslock` trigger; while that is active the LED
follows `EV_LED` events from *any* keyboard — including neru's uinput proxy — instead of only
writes to its own device, so the compositor's key-release update clears it. A udev rule forces
the trigger to `none`, and because the kernel re-applies the default on every enumeration the
rule has to live on disk:

```bash
sudo scripts/capslock-led-fix.sh          # install the rule (idempotent)
scripts/capslock-led-fix.sh --check       # read-only: prints every node's active trigger
```

Full story, including the A/B that separated the trigger from the compositor:
[BUG-014](../docs/BUGS.md#bug-014).

## Detect / Verify

```bash
./verify/40-keyboard-mouse.sh
```

Expect: unit active, all three hint chords present, scroll bindings present, contour
strategy in use, and the Caps Lock LED trigger on `none`.

Manual check, 30 seconds: focus a browser, press `Ctrl+Enter`, type two letters of a link
label. If labels appear in the top-left quadrant instead of on the links, contour detection
is off or the scale factor changed.

## Rollback

```bash
systemctl --user disable --now neru.service
mv ~/.config/neru/config.toml ~/.config/neru/config.toml.bak
sudo scripts/capslock-led-fix.sh --remove    # Caps Lock LED bug returns with it
```

## Notes

- **Bare `Ctrl+Super` cannot be a chord** — a binding needs a real key, and `Super` alone is
  GNOME Activities. Hence `Ctrl+Super+Enter`.
- Hints cover the GNOME top bar and tray icons, not just the focused window: the overlay is
  top-level rather than window-relative. That was the main NeverClick-parity gap, and it is
  closed.
- After a suspend, check the journal for `Input listeners reinitialized after sleep/wake`.
  neru survives, but its listeners are rebuilt; a restart is the fallback.
- `neru doctor` is the first thing to run when hints stop appearing — it separates
  accessibility, compositor, and config problems.

---

[← 30 · Guake + trays](30-guake-session-tray.md) · [All modules](../docs/README.md) · [50 · Super map →](50-shortcuts-webapps.md)
<!-- module-nav -->
