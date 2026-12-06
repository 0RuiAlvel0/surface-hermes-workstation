# AGENT.md — instructions for the agent doing the install

You are setting up a Linux workstation from a stock Ubuntu 24.04 install, reproducing
the machine described in `README.md`. This file is the operating manual. `manifest.json`
is the machine-readable plan. The runbooks are the commands.

Read this file completely before running anything.

---

## 0. The one-line brief a human gives you

> Clone/enter this repo. Read AGENT.md and manifest.json. Run `verify/verify-all`.
> Implement only the modules that are not green, in manifest order, one at a time,
> and stop to report after each. Never claim a module is done without its verify output.

That is the entire prompt. Everything below is what that sentence expands to.

---

## 1. Reconnaissance before the first command

Run, and keep the output:

```bash
. /etc/os-release && echo "$PRETTY_NAME"
echo "$XDG_SESSION_TYPE"                                  # must be wayland
gnome-shell --version
uname -r
systemd-detect-virt                                       # bare metal or VM?
cat /sys/class/dmi/id/product_name                       # hardware identity
lsblk -o NAME,FSTYPE,SIZE,MOUNTPOINT                     # is root encrypted?
```

Then classify:

| Finding | Consequence |
|---|---|
| `product_name` contains `Surface` | hardware-gated modules 10, 80, 95 apply |
| not a Surface | **skip** 10, 80, 95 entirely — do not run their install steps |
| `XDG_SESSION_TYPE` is `x11` | stop. This guide assumes Wayland; read README §"Why Wayland" before continuing |
| root is `ext4`/`xfs`, no `crypt` in `lsblk` | module 05 cannot be applied; tell the human now, not later |
| `systemd-detect-virt` says `kvm`/`oracle` | skip 80 (no IPU3), skip 95 |

Write these findings to `machine.md` at the repo root (create it; it is git-ignored).
It becomes the record of what this particular machine actually is.

**Module `-1-bootstrap` is human work, not agent work.** It happens before Hermes exists —
installer media, the encryption decision, the first boot, `hermes setup`. If its verify is
red, report exactly which check failed and stop; do not attempt to reinstall an OS, and do
not treat a machine that is merely missing the plugin as un-bootstrapped.

---

## 2. The loop

For each module in `manifest.json`, in order:

```
1. verify/<id>.sh          → already green?  report "SKIP (already satisfied)", next module.
2. open runbooks/<id>.md   → read "Preconditions". They fail?  report and STOP.
3. perform the "Do" steps  → one section at a time, never in bulk.
4. verify/<id>.sh          → still red?  read "Rollback", undo, report with evidence.
5. report                  → the format in §5.
```

Four rules that matter more than speed:

- **Never batch modules.** A failure in module 30 that you discover during 60 costs
  the human an afternoon of bisecting.
- **Never treat "the command exited 0" as verification.** A `systemctl enable --now`
  that exits 0 on a unit which then crash-loops is the single most common false pass
  in this repository. Run the verify script.
- **Never invent an output.** If a command is not available on this machine, say so.
  "I could not check X because Y is missing" is a valid report. A plausible-looking
  fake is not.
- **sudo prompts are the human's.** Do not try to work around a password prompt with
  `-S`, expect, or a NOPASSWD edit. Ask the human to run the command, or to authenticate.

---

## 3. What "idempotent" means here

Every runbook's first section is **Detect** — a check that answers "is this already
done, and is it done *this* way?" Two consequences:

- Re-running a whole module must be harmless. If yours is not, fix the runbook.
- A **partial** match is not a pass. Example: a `v4l2loopback` module loaded but with
  the wrong `card_label` is not "camera done" — it is "detect says: present and wrong".
  The runbook's Do section says how to correct it without a reboot.

When detect and verify disagree, trust verify. Detect exists to save work, not to declare
victory.

---

## 4. Hardware gates

`manifest.json` carries `"hardware_gate": "surface"`. Those modules are written against
**one** machine: Surface Book 1 with the Performance Base. On other hardware:

- Do not run them and do not silently substitute another approach.
- Report: "module 80-camera is gated to Surface Book 1 (IPU3 sensors ov5693/ov8865);
  this machine has no IPU3. Skipped, nothing changed."
- If the human wants the *pattern* rather than the Surface specifics (webcam bridge via
  v4l2loopback, on-demand privacy toggle), the runbook's "Generalising" section says
  which parts transfer.

---

## 5. Reporting format

After every module, exactly this — short, no narration:

```
MODULE 40-keyboard-mouse  → PASS
  applied : neru config written, unit enabled, 7 hotkeys present
  verify  : verify/40-keyboard-mouse.sh → 6/6 checks
  delta   : rebound hint chords to Ctrl+Enter/Shift+Enter/Alt+Enter per human preference
  next    : 50-shortcuts-webapps
```

On failure:

```
MODULE 60-tailscale  → FAIL at "tray unit start"
  evidence: systemctl --user status tailscale-systray → exit 1, "cannot open display"
  cause   : unit started before graphical-session.target
  tried   : added After=/PartOf= as in runbook
  state   : left disabled, nothing else changed
  ask     : is this a headless session?  (guide assumes a logged-in GNOME session)
```

Two paragraphs maximum. The human is reading these to decide whether to keep going.

---

## 6. Ordering constraints that are not obvious

- **`-1-bootstrap` precedes everything and has no agent in it.** By the time you can read
  the repo on the machine, it is already done — but its verify is the first thing
  `verify-all` runs, because "is this machine actually installed the way the guide assumes"
  is a question worth answering before touching a kernel. Red there means the human stops
  and fixes it, not you.
- **05-disk-encryption must be decided before the OS install.** It is listed second
  only so the manifest reads naturally. If the machine is already installed
  unencrypted, this module is *advice*, not a step — say so and move on.
- **20-hermes before 30.** Guake's startup hook launches the Hermes TUI; the hook is
  useless before the binary exists.
- **30 before 40.** The tray watchdog and the session tray are how the human *notices*
  that neru died. Without them, a neru crash is silent.
- **70-onedrive after 60.** The rclone config password lives in the login keyring; a
  keyring that is not unlocked yet produces a mount that starts and then fails with
  `couldn't decrypt`. The runbook's `StartLimitIntervalSec=0` + `Restart=always` is
  deliberate — it retries until PAM unlocks the keyring.
- **95 last.** It is diagnostic. Reading it earlier is fine; running it earlier wastes
  the human's time.

---

## 7. Things this guide deliberately does not do

State these plainly rather than improvising around them:

- It does not install the NVIDIA proprietary driver. The dGPU on this machine is not
  enumerated at all (module 95); there is nothing to install a driver *for*.
- It does not make the Surface camera look like Windows. 1280×720, uncalibrated ISP.
  That is the ceiling, and module 80 explains why.
- It does not make Bluetooth call audio work. HFP playback is dead on the Marvell
  chip. A2DP playback works; the microphone stays on the laptop.
- It does not hide how fragile hibernation is here. Lid close runs `suspend-then-hibernate`
  and the chain does complete (measured 19:49–20:10 on 2026-12-05), but only because of three
  workarounds: `HibernateMode=shutdown`, holding `iptsd` off across the whole transition, and
  releasing that hold outside the sleep unit's cgroup. Module 95 explains each one; repeated
  cycles work (a 12-hour overnight hibernate with the same boot id is on record).
- It does not turn off Secure Boot for you, or enrol MOK keys silently. `10-base-os`
  explains the choice and asks.

---

## 8. When the human asks for something outside the repo

They will. The repo is a snapshot of one good machine, not a policy. Two defaults:

- **Prefer the repo's existing tool for the job** (neru for pointer, `webapp` for a site,
  `focus-or-run` for "bring the app up"). Adding a second tool that does the same thing
  is how this kind of setup rots.
- **When you add something new, add it to the repo**: script in `scripts/`, unit in
  `systemd/`, a verify check in `verify/`, and a line in the runbook. Anything that
  only exists in `~/.local/bin` will be lost at the next reinstall — which is the exact
  problem this repository exists to solve.
- **Keep the map current.** A new module needs four things outside its own runbook: an
  entry in `manifest.json`, a row in `docs/README.md`, its verify script, and a
  `← prev · All modules · next →` footer — which also means updating the footer of the
  runbook that now precedes it. A module nobody can find from the index is a module
  nobody runs.

---

## 9. Keep `docs/BUGS.md` honest

It is a living list, not prose. Two rules:

- **Found a bug? Number it.** Add `BUG-NNN` with symptom, impact, the command that shows it,
  what you tried, and the cheapest next experiment. Never renumber; never reuse a number.
- **Fixed a bug? Move it, don't delete it.** Set `Status: fixed`, move it under *Recently
  fixed* with the date and the actual cause. A deleted entry is how the same afternoon gets
  spent twice.

Never edit an entry to match current behaviour. If the behaviour is still broken, the entry
still says so — that is the entire value of keeping this in git rather than in a blog post.
