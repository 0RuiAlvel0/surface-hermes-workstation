# 95 — The two that still bite: dGPU, and sleep

**Goal:** understand exactly what is broken, what was ruled out, and what you are living
with. **This module fixes nothing.** It is diagnostic, and it is the most useful chapter in
the repo for anyone with the same hardware.
**Time:** 20 min.

---

## 95.1 — The discrete GPU is never enumerated

### Symptom

`lspci` lists one GPU, the Intel HD 520. No NVIDIA device at all. `surface dgpu id` says
`Error: No discrete GPU found`. Any guide that starts at "install the NVIDIA driver" cannot
proceed, because there is nothing for a driver to bind to.

### What is actually true on this machine

| Fact | Evidence |
|---|---|
| The base **is** attached | two batteries: the clipboard's and the base's (`/sys/class/power_supply/BAT*`) |
| The dGPU **power switch exists and is bound** | `/sys/devices/platform/MSHW0041:00/dgpu_power`, driver `surfacebook1_dgpu_switch` |
| The card is **powered off** | `slot4/adapter = 0`, no `10de:` on the PCI bus |
| `nouveau` is **available and not blacklisted** | `nouveau.ko` present in `/lib/modules/$(uname -r)` |
| `nouveau` is **not loaded** | `lsmod | grep nouveau` → empty |
| `nvidia` is **not installed** | `modinfo nvidia` → not found |

### Why that combination means "off", not "missing"

On a Surface Book the dGPU sits behind a hardware power switch that the firmware keeps
open. It is closed only when something claims the device — historically the `nouveau` driver
triggering `surfacebook1_dgpu_switch`. On this machine nothing claims it: `nouveau` is
present but not loaded, and no NVIDIA driver is installed. The switch therefore stays open,
the PCIe slot stays empty, and `lspci` truthfully reports no GPU. The card is not broken and
not "poorly detected" — nothing has asked for it.

### Probe it

`scripts/dgpu-probe.sh` forces the question. It writes `1` to the switch, waits, rescans
PCIe, reports what appeared, then switches back off:

```bash
sudo ~/projects/surface-hermes-workstation/scripts/dgpu-probe.sh
```

Read the verdict line:

- **`DISCRETE GPU PRESENT` with a `10de:` id** → the card works and the base is a
  Performance Base. Then the fix is to load a driver at boot so the switch closes by
  itself: `echo nouveau > /etc/modules-load.d/nouveau.conf` (or install the proprietary
  driver and accept the DKMS rebuilds).
- **No `10de:` after the switch was closed** → the attached base has no dGPU (a standard
  base), or the card is dead. This is the current reading on this machine, and it is the
  honest explanation for "issues detecting the NVIDIA GPU on the performance base": the base
  attached here does not offer one.

### The compromise

Nothing to compromise *if* the base has no GPU — but it does mean the machine is
Intel-only, with everything that follows: no CUDA, no GPU video encode, no games. If you
own both bases, note in `machine.md` which serial is attached when the GPU is present, so
"it used to work" has a concrete meaning next time.

---

## 95.2 — Closing the lid ends the session

### Symptom

The machine sleeps and wakes. On wake you are at the **GDM login screen**, and everything
that was open is gone. Not a crash on resume — the session died *during* the suspend.

### The log, unedited

```
14:36:42 systemd-logind: Lid closed.
14:36:42 systemd-logind: Suspending...
14:36:42 NetworkManager: sleep: sleep requested (sleeping: no enabled: yes)
14:36:43 <gnome-shell writes an apport crash report: Signal 11 / SIGSEGV>
14:37:09 kernel: PM: suspend entry (s2idle)      ← 27 s late, waiting on the dying session
17:11:36 kernel: PM: suspend exit
17:11:37 gdm3: on_display_added
17:11:51 gdm-password: session opened for user ...  ← a brand-new session
```

Three suspends in the recorded history (Nov 2, Nov 21, Nov 25) and **two of them ended this
way**. The kernel side is fine: `s2idle` entry and exit, correct durations (2h15m, 2h34m —
`tailscaled` even logs `time jump detected, probably wake from sleep`).

### Diagnose it yourself

```bash
cat /sys/power/mem_sleep            # [s2idle] — deep/S3 is not offered on this box
ls -l /var/crash/*gnome-shell*      # the crash report is the evidence
journalctl -b -1 --since "<lid close time>" | grep -E 'Lid closed|Suspending|PM: suspend|session opened'
```

The crash file is a full apport report (`ProblemType: Crash`, `Signal: 11`,
`ExecutablePath: /usr/bin/gnome-shell`). It is the artifact to attach to an upstream bug —
the stack trace is inside the core, not in the journal.

### What was tried, and what it bought

- **Suspend scripts.** Earlier attempts left `~/fix-surface-suspend.sh`,
  `~/setup-hibernate.sh`, `~/surface-revive.log` in the home directory. They changed
  nothing durable: the symptom is unchanged today, which is why this module documents it
  instead of shipping a fix.
- **Checking the kernel path.** Rule it out first: if `PM: suspend entry` and
  `PM: suspend exit` both appear with sane durations, the kernel did its job. Suspects that
  remain are all in the session: the shell's own suspend/lock path, and the SNI/appindicator
  chain that the four tray icons (modules 30, 60) hang off.
- **The obvious experiments, in order of cost:** disable the appindicator extension and
  suspend twice; stop `iptsd` and suspend twice; log in as a fresh user with no extensions
  and suspend twice. Two suspends each, because it is intermittent — one clean test proves
  nothing.

### The compromise (what this machine actually does)

1. **Treat the lid as a logout.** Save before closing it. It is honest and it is free.
2. **Or stop the machine from sleeping on lid close** — `/etc/systemd/logind.conf.d/10-lid.conf`:

```ini
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
```

   The session survives; the battery drains at `s2idle` rates. With a 3000×2000 panel and
   no GPU, that is roughly 4–6 hours, not a day.
3. **Do not expect hibernate to rescue you.** It freezes through a similar path; if
   gnome-shell is what dies, it dies there too.

### Why this chapter is in the repo

Because the honest version of a setup guide ends with the things that do not work, measured
and explained, rather than implying everything does. A reader who hits the same crash now
has: the symptom, the log signature, the crash file, the ruled-out causes, and two
workarounds. That is worth more than a third "10 tips to speed up Linux" post.

---

[← 90 · Bluetooth audio](90-bluetooth-audio.md) · [All modules](../docs/README.md)
<!-- module-nav -->
