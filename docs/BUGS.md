# Bugs and annoyances

A living list. The article says what works; this file says what does not, what it costs, and
what to try next. It is versioned with the repo precisely so it can change as the
implementation changes — a bug that gets fixed moves to *Recently fixed*, and a new annoyance
gets a number instead of a shrug.

**Status vocabulary** — use exactly these words:

| Status | Means |
|---|---|
| `open` | reproduces, not addressed |
| `partial` | works well enough to use, with a known failure mode |
| `worked around` | the machine is usable; the underlying cause is still there |
| `upstream` | not ours to fix; the evidence is collected for a report |
| `fixed` | closed, with the commit or the date |

**Rules for this file**

1. One entry per problem, numbered `BUG-NNN`, never renumbered or reused.
2. Every entry has **Symptom** (what you see), **Impact** (what it costs), **Evidence** (the
   command and its output, not a memory), **Workaround**, **Next step** (the cheapest
   experiment that would move it), **Status**.
3. A fix moves the entry to *Recently fixed* with the version and date; it is not deleted.
   Deleting it is how the same bug gets rediscovered next year.

---

## Index

| # | Area | Status | Summary |
|---|---|---|---|
| [BUG-001](#bug-001) | keyboard pointer | `partial` | Hint labels miss many targets that matter |
| [BUG-002](#bug-002) | keyboard pointer | `open` | Dense screens: labels overlap and become unreadable |
| [BUG-003](#bug-003) | terminal | `open` | Copy/paste inside Guake is unreliable |
| BUG-004 | power | `fixed` | Lid close ended the GNOME session — see *Recently fixed* |
| [BUG-005](#bug-005) | audio | `upstream` | Bluetooth HFP playback is silent |
| [BUG-006](#bug-006) | graphics | `open` | Discrete GPU is never enumerated |
| [BUG-007](#bug-007) | camera | `upstream` | 720p cap and uncalibrated colour |
| [BUG-008](#bug-008) | camera / Firefox | `worked around` | Camera portal cannot attach its permission dialog |
| [BUG-009](#bug-009) | tray | `worked around` | Tray icons vanish after logout |
| BUG-010 | rebuild | `fixed` | Session-status plugin was missing from the repo — see *Recently fixed* |
| [BUG-011](#bug-011) | power | `worked around` | `iptsd` refuses to freeze; now held off for the whole transition |
| [BUG-012](#bug-012) | power | `worked around` | Lid → sleep → hibernate now completes (19:49–20:10, 2026-12-05) |
| [BUG-013](#bug-013) | input | `worked around` | Touchpad goes mute after aborted sleep cycles |
| [BUG-014](#bug-014) | input | `fixed` | Caps Lock LED dies the moment the key is released |

---

<a id="bug-001"></a>
## BUG-001 — Hint labels miss many targets

**Status:** `partial` · first seen 2026-10 · area: keyboard pointer

**Symptom.** Press `Ctrl+Enter` on a page with obvious buttons and some of them get no label
at all. Links and menu items usually work; canvas-rendered UI, parts of some web apps, and
chunks of the GNOME shell do nothing.

**Impact.** The click flow cannot be trusted, so the mouse is still on the desk. This is the
single biggest gap between this setup and NeverClick.

**Evidence.**
```bash
neru doctor                      # reports the accessibility bridge as healthy
# a target with no label also has no AT-SPI node:
gdbus call --session --dest org.a11y.Bus --object-path /org/a11y/bus \
  --method org.a11y.Bus.GetAddress
```
The tools that do not get labels generally do not appear in the accessibility tree at all —
which means no hint algorithm can find them, only a pixel-based one.

**What has been tried.** Contour (pixel) detection instead of AT-SPI extents — this fixed
*placement* (HiDPI) but not *coverage*; the detector still needs a plausible clickable shape.

**Workaround.** Use the scroll picker to put the pointer near the target, then click with the
trackpad once.

**Next step.** Compare `hints --strategy ax` against `--strategy contour` on the same screen
and log which roles are present. If a target is genuinely absent from the tree, the fix is a
different strategy (image-diffing the window) rather than a config change — worth reporting
upstream with the role list.

---

<a id="bug-002"></a>
## BUG-002 — Dense screens: labels overlap and become unreadable

**Status:** `open` · first seen 2026-11 · area: keyboard pointer

**Symptom.** On a screen with many targets, hints land on top of each other and the characters
you are supposed to type are hidden under a neighbouring label.

**Impact.** The flow fails exactly where it would be most valuable — dense dashboards, IDEs,
toolbars. You cannot type a label you cannot read.

**Evidence.** Reproduces reliably on any tightly-packed toolbar at 2× scale. The label
alphabet is fixed at 36 characters (`1-9 q w e r t y …`), so a screen with more than ~36
targets must use multi-character codes, which are longer and overlap more.

**What has been tried.** Nothing yet beyond switching to contour detection.

**Workaround.** Zoom the window out, or scroll the dense region into a sparser view first.

**Next step**, cheapest first:
1. Raise `[hints.ui] font_size` from `10` and enable `[hints.boundary_highlight]`
   (currently `enabled = false`) so each label sits on a visible pill.
2. Filter tiny targets — a minimum hint size in `[hints]` — so toolbar noise stops consuming
   labels.
3. Force single-character hints and cap the number of simultaneous targets; a two-pass
   "first 36, then the rest" beats one unreadable layer.

---

<a id="bug-003"></a>
## BUG-003 — Copy/paste inside Guake is unreliable

**Status:** `open` · first seen 2026-11 · area: terminal

**Symptom.** Pasting into the Guake terminal (and the agent TUI inside it) sometimes does
nothing, and sometimes drops the first line of a multi-line paste. Copying out is similarly
hit and miss.

**Impact.** Every workflow that moves text between the terminal and a browser — which is most
of them — needs a retry or a detour through a file.

**Evidence.**
```bash
gsettings list-recursively guake.keybindings.local | grep -E 'clipboard|select'
#   clipboard-copy  '<Control><Shift>c'
#   clipboard-paste '<Control><Shift>v'
#   select-all      '<Control><Shift>a'

scripts/shortcuts -a | grep -i clipboard
#   Ctrl+Shift+C   clipboard copy
#   Ctrl+Shift+V   clipboard paste      <- no global shortcut shadows them

wl-copy "probe" && wl-paste           # works: the compositor clipboard is healthy
```

So three things are already ruled out: the bindings exist, nothing global shadows them, and
the Wayland clipboard itself works. That leaves the path between them.

There is one more piece of evidence, and it is the strongest lead: **this exact failure mode is
already documented in neru's own config on this machine.**

```toml
[sticky_modifiers]
# disabled: sticky-modifier tap detection appears to swallow Ctrl/Shift presses before
# the global hotkey matcher sees them, so "Ctrl+Enter" / "Shift+Enter" never matched
# (only "Alt+Enter" did). Re-enable if you want tap-to-latch modifiers back.
enabled = false
```

With tap-to-latch enabled, a quick `Ctrl` tap was consumed before the matcher saw it — the same
class of bug as "paste sometimes does nothing". It is disabled now, which means the obvious
culprit is off, but the mechanism is proven to exist in this build's input path.

**Hypotheses, in order of likelihood.**
1. **neru's evdev proxy eating modifier presses.** Proven above for the latch case; the
   question is whether the proxy also swallows a `Ctrl` that arrives marginally early during
   normal use. Test by stopping `neru.service` and repeating the paste ten times. If it becomes
   reliable, the fix is `excluded_apps` for the terminal, not a change of habits.
2. **Bracketed paste into the TUI.** A multi-line paste arriving as one bracketed block can
   be consumed as a single "line" by a readline-style loop, which looks exactly like "drops
   the first line".
3. **Clipboard ownership lost when Guake hides.** Wayland clipboard handoff for a window that
   unmaps mid-transfer.

**Workaround.** Paste through a file (`pbpaste`-style: `wl-paste > /tmp/x` then read it), or
paste into a normal terminal window instead of the drop-down.

**Next step.** Run the three tests above in order — they take five minutes each and
hypothesis 1 is a one-line check. Record which one reproduces before changing any config.

---

<a id="bug-011"></a>
## BUG-011 — `iptsd` refuses to freeze, so hibernate aborts after exactly 20 s

**Status:** `worked around` · first seen 2026-12 · area: power

**Symptom.** Hibernation starts, the screen blanks, and 20 seconds later the machine is awake
again with nothing written. systemd reports `Failed to put system to sleep. System resumed
again: Device or resource busy`, and `suspend-then-hibernate` logs `Couldn't hibernate, will
try to suspend again.`

**Impact.** Hibernation is unusable after any resume, and each failed cycle crashes `iptsd`
(apport) and can leave the type cover mute (BUG-013).

**Evidence.** The journal never shows why — the reason is in the kernel ring buffer:

```
$ sudo dmesg -k | grep -A6 'Freezing user space'
Freezing user space processes failed after 20.006 seconds (1 tasks refusing to freeze):
task:iptsd  state:R  running task  pid:12301 ppid:1
Call Trace: ... __schedule ... rpm_suspend+0x9f/0x610 ... mei_msg_hdr_init [mei]
```

The tell is the timing: every failed hibernate shows `hibernation entry` and
`hibernation exit` exactly 20.00x s apart. `iptsd` is spinning in a kernel path around the MEI
device, so it never reaches a freeze point.

**What has been tried.** The obvious theory was stale wakeup sources (`ADP1` and the lid
`PNP0C0D` pin `active_count=1` forever), but a hibernate succeeded with them pinned, so they are
a symptom, not the cause. A settle delay before hibernating changed nothing. `pm_debug_messages=1`
is what makes the freeze failure visible at all; `journalctl` alone does not show it.

**Workaround.** Two pieces, because stopping the daemon is not enough — the IPTS device
re-enumerates on resume and `50-iptsd.rules` starts the daemon again about a second before the
hibernate step, by which time it is already wedged and unstoppable:

1. `/usr/lib/systemd/system-sleep/40-iptsd-freeze-fix` (from
   `scripts/hibernate-iptsd-freeze-fix.sh`) stops every `iptsd@*.service` instance and creates
   `/run/iptsd-hold` for the duration of the transition.
2. `/etc/udev/rules.d/60-iptsd-hold.rules` clears `SYSTEMD_WANTS` while that flag exists, so
   udev cannot restart the unit mid-transition.

The release runs out-of-band (`systemd-run --on-active=20s`, not a background child of the hook —
the sleep unit's cgroup is torn down and kills those), and `iptsd-hold-expire.timer` removes a
stale flag after five minutes so a dead release job cannot leave the touchscreen mute.

Verified: `[pre] no active iptsd units, hold in place` before the hibernate, and
`Freezing user space processes completed` where it used to time out.

**Next step.** Check whether the wedge is the MEI device rather than the daemon — unbind/rebind
`mei_me` before hibernating and see if `iptsd` can stay up. Either way this is worth reporting
to linux-surface with the trace above; the daemon should not be unfreezable after a resume.

---

<a id="bug-012"></a>
## BUG-012 — Lid → sleep → hibernate: three failures, now worked around

**Status:** `worked around` · first seen 2026-12 · area: power · detail in `runbooks/95-dgpu-sleep.md`

**Symptom.** Lid closed, `suspend-then-hibernate` runs. At `HibernateDelaySec` the RTC alarm
fires on time, the hibernate step fails, and systemd falls back to suspending — then repeats
forever, waking the machine every cycle.

**Impact.** The feature this was built for does not exist. Each cycle costs a wake plus a
device suspend/resume without any sleep, which is what broke the touchpad (BUG-013).

**Evidence.**

```
18:25:18  systemd-sleep: Performing sleep operation 'suspend'
18:28:18  kernel: PM: Triggering wakeup from IRQ 9 / ACPI fixed event wakeup
18:28:19  systemd-sleep: Performing sleep operation 'hibernate'
18:28:39  kernel: PM: hibernation: hibernation exit          ← 20 s, iptsd freeze
18:28:39  systemd-sleep: Couldn't hibernate, will try to suspend again.
```

Three distinct failure modes, in order of when they bite:

1. `HibernateMode=platform` — the firmware's S4 entry returns immediately
   (`ACPI: PM: Waking up from system sleep state S4`), no image, both modes tried.
2. `iptsd` refusing to freeze — BUG-011, fixed by the hook.
3. A hibernate that is *not the first of the boot* takes the kernel's
   `Hibernation image restored successfully` branch with no power cycle and no image: it
   behaves as if it had just resumed.

The one success in the whole session was `HibernateMode=shutdown`, first hibernate after a cold
boot, from a settled system: image written, ~90 s powered off, session restored, boot id
unchanged, swap back to 0 B.

**What fixed it.** Not one change but three, each hidden behind the previous one:

1. `HibernateMode=shutdown` — `platform` never writes an image (see above).
2. Holding `iptsd` off for the *whole* transition, not just before the suspend — the daemon is
   restarted by udev on resume and wedges immediately (BUG-011).
3. Releasing that hold out-of-band, because the hook's own background child dies with the sleep
   unit's cgroup — the first successful run left `/run/iptsd-hold` behind and the touchscreen
   dead until it was removed by hand.

**The successful run**, 2026-12-05:

```
19:49:59  systemd-logind: Lid closed.
19:50:02  systemd-sleep: Performing sleep operation 'suspend'
19:53:03  systemd-sleep: Performing sleep operation 'hibernate'
          <machine powered off — 17 minutes with no journal at all>
20:10:23  tailscaled: time jump detected (slept 20m23s), probably wake from sleep
20:10:23  kernel: PM: hibernation: hibernation exit
20:10:23  systemd-logind: Lid opened.
```

No `Couldn't hibernate`, same boot id, swap back to `0 B`. That is a complete
suspend-then-hibernate cycle: three minutes of `s2idle`, then off.

**Workaround.** `HandleLidSwitch=suspend-then-hibernate` with `HibernateDelaySec` set to taste;
`scripts/hibernate-setup.sh` installs all of it.

**Later evidence (2026-12-05 → 06).** The "one hibernate per boot" reading in the first version of
this entry was wrong. A second hibernate in the same boot worked that evening and stayed off for
twelve hours:

```
21:07:52  kernel: PM: hibernation: hibernation entry
          <12 h 03 m with no journal lines at all>
09:10:40  tailscaled: time jump detected (slept 12h32m50s)
09:10:40  kernel: PM: hibernation: hibernation exit
```

Same boot id, swap back to `0 B`, and `[pre] no active iptsd units, hold in place` before it.
The `Hibernation image restored successfully` branch appeared only in attempts where `iptsd` was
still running during the transition — it is iptsd interference with the snapshot, not a per-boot
kernel limit.

**Next step.** File the iptsd/MEI interference upstream (BUG-011's trace is the useful artefact);
nothing else here is ours to fix.

---

<a id="bug-013"></a>
## BUG-013 — Touchpad goes mute after aborted sleep cycles

**Status:** `worked around` · first seen 2026-12 · area: input

**Symptom.** Keyboard works, touchscreen works, pointer does not move. The touchpad device is
present and registered, `gsettings ... send-events` is `enabled`, and the compositor holds the
device open — it simply produces no events.

**Impact.** No pointer at all until the base connector is re-seated. There is no keyboard-only
recovery, and the usual udev rebinds, USB re-enumeration, VT switch and reboot all fail.

**Evidence.** Raw reads separate hardware from compositor cleanly:

```bash
$ sudo cat /dev/input/event12 | wc -c        # touchscreen (IPTSD virtual) — works
41736
$ sudo cat /dev/input/event2 /dev/input/event4 | wc -c   # type-cover mouse + touchpad
0
```

Same devices, same 120 s window: the touchscreen reports, the type cover's pointer collections
report nothing. `hid-multitouch` registered them, `libinput` has no complaint, and mutter holds
`event2`/`event4` — none of which matters if no reports arrive.

**What has been tried.** HID interface rebind (`usbhid/unbind` + `bind`), full USB device
re-enumeration (`usb/unbind` + `bind` on `1-1.4`), a reboot, a VT round-trip, and turning off
`disable-while-typing`. None restored it.

**Workaround.** Detach the clipboard from the base and re-attach it. That re-seats the connector
carrying the touchpad's HID lines and the pointer returns immediately — confirmed on this
machine after everything above had failed.

**Next step.** If it recurs, run the two `cat` commands first, before touching udev: 40 kB vs 0 B
tells you "re-seat the base" in ten seconds.

---

<a id="bug-014"></a>
## BUG-014 — Caps Lock LED dies the moment the key is released

**Status:** `fixed` · first seen 2026-12 · fixed 2026-12-10 · area: input

**Symptom.** Press Caps Lock: the LED on the key lights, the lock engages, and the light goes
dark as the key comes back up. Typing stays correctly capitalised, so the lock itself is fine and
only the indicator is wrong.

**Impact.** You cannot tell whether the lock is on without typing. On a keyboard-first machine
that is how a password gets typed in the wrong case.

**Evidence.** Polling the LED node every 3 ms while typing turns one steady state into a flapping
one:

```
$ while :; do cat /sys/class/leds/input62::capslock/brightness; sleep 0.003; done | uniq
0
1            <- press
0            <- release, 94 ms - 4 s later depending on how long the key was held
```

The hardware is healthy: `/proc/bus/input/devices` shows a plain USB HID keyboard (`045e:07cd`),
the node has `max_brightness=1`, and `echo 1 > …/brightness` lights the LED immediately.

**Cause.** `drivers/input/input-leds.c` registers every `::capslock` LED classdev with
`kbd-capslock` as its default trigger. While that trigger is active the LED is driven by `EV_LED`
events from **any** keyboard in the system — including the uinput proxy node neru re-emits typing
through — instead of only by writes to its own device. The compositor's key-release LED update
therefore lands on it and clears it. The kernel re-applies the default trigger on every
enumeration, which is why the symptom came and went across detach/attach and suspend cycles.

**The A/B that settled it**, both runs with no helper running:

| trigger | Caps Lock held, then released |
|---|---|
| `[kbd-capslock]` | lights, dies on release — bug reproduced |
| `[none]` | stays lit, and clears correctly when the lock is turned off |

**Fix.** `config/udev/99-capslock-led-trigger.rules`, installed by `scripts/capslock-led-fix.sh`:

```
SUBSYSTEM=="leds", KERNEL=="input*::capslock", ATTR{trigger}="none"
```

Verified 2026-12-10: the trigger flips `[kbd-capslock]` → `[none]` live, and the LED then stays
lit for as long as the lock is on. `verify/40-keyboard-mouse.sh` fails if the rule is missing.

**Wrong turns, recorded so they are not repeated.**

1. The compositor was blamed first — mutter does write LED state on key events, and the timing
   looked exactly like a key-release write. It is one; it is only fatal with the trigger on.
2. A root daemon was built that re-asserted the LED node after every key event. It did keep the
   LED lit, at the cost of a few ms of flicker per keystroke and a daemon that turned out to be
   unnecessary. The A/B above is what retired it.
3. Reading a probe's write back after a delay, with that daemon still running, looked like the
   hardware reverting the LED within 50 ms. It was the daemon asserting the opposite state — stop
   the helper before measuring.

**Next step.** None. The rule becomes unnecessary only if a kernel stops defaulting `::capslock`
to `kbd-capslock`, or a compositor re-asserts after the trigger fires.

---

<a id="bug-005"></a>
## BUG-005 — Bluetooth HFP playback is silent

**Status:** `upstream` · area: audio · detail in `runbooks/90-bluetooth-audio.md`

**Evidence.** HFP capture records clean; HFP playback is silent in mSBC and CVSD.
`hci0: corrupted SCO packet` clusters around the A2DP ↔ HFP switch.

**Workaround.** A2DP for playback, laptop microphone for capture, never select the headset
mic.

**Next step.** Marvell 88W8897 firmware territory. The useful contribution is a clean
reproduction in the upstream bug tracker, not another local experiment.

---

<a id="bug-006"></a>
## BUG-006 — Discrete GPU is never enumerated

**Status:** `open` · area: graphics · detail in `runbooks/95-dgpu-sleep.md`

**Evidence.** `surface dgpu id` → `Error: No discrete GPU found`; no `10de:` on the PCI bus;
`nouveau` installed, not blacklisted, not loaded; the power switch node exists and is bound.

**Workaround.** None needed for this workload — the machine runs on the Intel GPU.

**Next step.** Run `scripts/dgpu-probe.sh` with the Performance Base attached; if a `10de:`
device appears, the fix is loading `nouveau` at boot so the switch closes by itself.

---

<a id="bug-007"></a>
## BUG-007 — Camera is 720p with uncalibrated colour

**Status:** `upstream` · area: camera · detail in `runbooks/80-camera.md`

**Evidence.** IPU3 viewfinder caps at 1280×720; libcamera ships no tuning file for
ov5693/ov8865 at any released version.

**Workaround.** `gamma=1.6` + saturation in the GStreamer chain (YAVG 84 → 127 measured).

**Next step.** Nothing local will beat the missing calibration; contribute a tuning file or
wait for one.

**Checked upstream 2026-12-10.** [linux-surface#2401](https://github.com/linux-surface/linux-surface/issues/2401)
(the OV9734 fix for Surface Laptop 2, plus #993 and discussion #2035 behind it) does not apply:
different machine, different sensor. Book 1 carries ov5693/ov8865/ov7251, all of which already
probe and stream here — `cam -l` lists both cameras and the front bridge produced a clean 720p
frame on `7.3.6-1-surface`. Those three patches are kernel-side (bridge table entry,
`-EPROBE_DEFER` in probe, INT3472 clock/reset via runtime PM) and change nothing about IPA
tuning or the viewfinder cap. Keep that patch shape as the template if a sensor stops binding
after a kernel update, and the runtime-PM-only lesson from it: system-sleep callbacks in the
sensor driver race with `ipu3-cio2`'s own `.s_stream()` across s2idle.

---

<a id="bug-008"></a>
## BUG-008 — Camera portal cannot attach its permission dialog

**Status:** `worked around` · area: camera / Firefox

**Symptom.** Every `getUserMedia` returns `NotAllowedError` even with the camera enumerated.

**Evidence.** GNOME log: *"Failed to associate portal window with parent window"* (GNOME 46).

**Workaround.** `user_pref("media.webrtc.camera.allow-pipewire", false)` in the Firefox
profile's `user.js`, so Firefox opens `/dev/video42` directly.

**Next step.** Re-test after a GNOME upgrade; if the portal is fixed, drop the pref.

---

<a id="bug-009"></a>
## BUG-009 — Tray icons vanish after logout

**Status:** `worked around` · area: tray

**Symptom.** After logging out and back in, the Hermes and Tailscale tray icons are gone until
the session is restarted again.

**Cause.** Both units are `PartOf=graphical-session.target`; `default.target` never re-fires
that target afterwards under lingering.

**Workaround.** `hermes-tray-watchdog.timer` restarts anything missing every two minutes, and
`WantedBy=` lists `graphical-session.target` explicitly.

**Next step.** None pressing — the watchdog makes it invisible. Worth revisiting if a future
GNOME changes target semantics again.

---

## Recently fixed

*(append-only: newest first)*

| Date | Bug | What changed |
|---|---|---|
| 2026-12-10 | BUG-014 | Caps Lock LED no longer dies on key release. `input-leds` registers `::capslock` with the `kbd-capslock` trigger, so the LED follows `EV_LED` events from every keyboard (including neru's uinput proxy) and the compositor's release-time write cleared it. A udev rule forces `trigger=none` (`scripts/capslock-led-fix.sh`); `verify/40` fails without it. |
| 2026-12-05 | BUG-004 | Lid close no longer ends the session. Stopped reproducing before it was explained: three suspends on 2026-12-05 (17 min, 3 min, 3 min) all returned into the live session — `gnome-shell` kept its PID, the lock screen came and went in place, and the apport `SIGSEGV` report has not recurred. **Cause unproven**; the old crash signature stays in `runbooks/95-dgpu-sleep.md` so it can still be matched if it returns. |
| 2026-12-05 | BUG-010 | The session-status plugin now ships in `config/plugins/hermes-session-status/` and `./install.sh --module 20` places it; `verify/20-hermes.sh` fails rather than advising when it is absent. Cause: the plugin lived only in `~/.hermes/plugins` on the reference machine, so anyone rebuilding from this repo got a tray that could never turn red. |

---

## Adding an entry

Copy this skeleton, give it the next number, add a row to the index, and keep the anchor:

```markdown
<a id="bug-0NN"></a>
## BUG-0NN — Short title

**Status:** `open` · first seen YYYY-MM · area: ...

**Symptom.** What you see, in the user's words.

**Impact.** What it costs — time, a workaround, or a whole workflow.

**Evidence.** The command and its actual output. Not a memory of it.

**What has been tried.** So the next person does not repeat it.

**Workaround.** What to do today.

**Next step.** The cheapest experiment that would move this forward, in order.
```

When a bug is fixed: set `Status: fixed`, move the entry under *Recently fixed* with the date,
and leave a one-line note saying what the actual cause was. Guessing wrong in the article is
cheap; guessing wrong in the bug list costs somebody an afternoon.
