# 95 — The three that still bite: dGPU, sleep, and hibernate

**Goal:** understand exactly what is broken, what was ruled out, and what you are living
with — including the one hibernate recipe that works and the three that do not.
**This module fixes nothing.** It is diagnostic, and it is the most useful chapter in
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

## 95.2 — Sleep and hibernate: what this machine actually does

### Sleep: s2idle, and the session survives

The old symptom is gone. Until late 2026 a lid close ended the session — `gnome-shell` segfaulted
one second after `Suspending...`, the session tore down, and wake landed on the GDM login screen
(two of three suspends). BUG-004 tracked it; it has not recurred.

Measured on 2026-12-05, three suspends inside one session:

```
16:43:15 systemd-logind: Lid closed.
16:43:48 kernel: PM: suspend entry (s2idle)
17:00:50 kernel: PM: suspend exit            ← 17 minutes
         tailscaled[19566]: monitor: time jump detected (slept 17m2s), probably wake from sleep
         systemd-logind: Lid opened.
```

What "session intact" means concretely: `gnome-shell` kept the same PID, the screen lock came and
went in place, `gdm-password` unlocked the login keyring, and `iptsd`, `neru`, tailscale and
NetworkManager all re-initialised themselves. Nothing was lost.

Drain in that state is **~2–4 %/h** (a 17-minute and two 3-minute cycles, internal panel at 2×,
against an awake rate of ~12–15 %/h). There is no S3 to choose instead: the firmware advertises
`S0 S4 S5`, so `/sys/power/mem_sleep` offers `[s2idle]` only.

### Hibernate: real, but only once per cold boot

`scripts/hibernate-setup.sh` does the configuration: a swap area at least as large as RAM,
`resume=` plus `resume_offset=` on the kernel command line, `HibernateMode=shutdown`, and a
`system-sleep` hook that keeps `iptsd` out of the freeze.

The one verified end-to-end hibernate:

```
18:21:38  <last journal line before the gap — image written, machine off>
18:23:07  tailscaled: time jump detected (slept 1m30s), probably wake from sleep
          kernel: PM: hibernation: Hibernation image restored successfully.
```

Boot id unchanged, swap back to 0 B, and the shell that was running before the power-off continued
afterwards — the strongest available evidence that an image was written and loaded.

Three failure modes, all measured:

| Mode | What happens | Evidence |
|---|---|---|
| `HibernateMode=platform` | ACPI S4 entry returns immediately, no image | `ACPI: PM: Waking up from system sleep state S4` with no `Image saving` lines |
| `iptsd` spinning after a resume | the freeze times out after exactly 20 s | `Freezing user space processes failed after 20.006 seconds … task:iptsd state:R` |
| a second hibernate in one boot | the kernel takes its resume branch and writes nothing | `Hibernation image restored successfully` with no power cycle |

Only `shutdown` mode writes an image, and only the first hibernate after a cold boot completes.

### Diagnose it yourself

```bash
cat /sys/power/mem_sleep                  # [s2idle] — deep/S3 is not offered
cat /sys/power/disk                       # [platform] …; shutdown is the mode that works
sudo dmesg -k | grep -E 'Freezing user space|hibernation|Image saving'
```

The freeze failure **never reaches `journalctl`** — it only shows up in `dmesg`, which is why the
first half of this investigation chased wakeup sources instead. And the ten-second test for the
touchpad trap below:

```bash
sudo cat /dev/input/event12 | wc -c                        # touchscreen: tens of kB
sudo cat /dev/input/event2 /dev/input/event4 | wc -c       # type cover: 0 while it is mute
```

### The compromise

1. Lid close is `s2idle` (`HandleLidSwitch=suspend`). It works, it resumes instantly, it costs
   ~2–4 %/h.
2. Hibernate is a deliberate command: `sudo systemctl hibernate` when you want the machine cold
   and the session back.
3. **Do not close the lid expecting hibernation.** It will wake on the RTC alarm, fail the
   hibernate, fall back to suspending, and repeat every `HibernateDelaySec` — see BUG-012.

### The hardware trap that costs an afternoon

Each failed cycle is a full device suspend/resume with no sleep. After several of them the type
cover's pointer collections went mute while the keyboard and touchscreen kept working — 40 kB from
the touchscreen and 0 B from the touchpad in the same window. Nothing in software fixed it: HID
interface rebind, full USB re-enumeration, a reboot and a VT round-trip all failed. **Detaching and
re-attaching the clipboard did, immediately.** If the pointer dies after a sleep experiment,
re-seat the base before debugging anything else (BUG-013).

### Why this chapter is in the repo

Because the honest version of a setup guide ends with the things that do not work, measured
and explained, rather than implying everything does. A reader who hits the same problems now
has: the symptoms, the log signatures, the failure modes ruled out one at a time, the one
hibernate recipe that survives a power cycle, and the ten-second test that says "re-seat the
base". That is worth more than a third "10 tips to speed up Linux" post.

---

[← 90 · Bluetooth audio](90-bluetooth-audio.md) · [All modules](../docs/README.md)
<!-- module-nav -->
