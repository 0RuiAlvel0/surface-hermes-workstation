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

### Hibernate: it works, and it took three fixes

`scripts/hibernate-setup.sh` installs all of it: swap at least as large as RAM, `resume=` plus
`resume_offset=`, `HibernateMode=shutdown`, the `iptsd` hold hook, the udev hold rule, and a
timer that clears a leaked hold.

The full cycle, measured 2026-12-05:

```
19:49:59  systemd-logind: Lid closed.
19:50:02  systemd-sleep: Performing sleep operation 'suspend'
19:53:03  systemd-sleep: Performing sleep operation 'hibernate'   ← RTC alarm, on time
          <17 minutes with no journal at all: the machine is off>
20:10:23  tailscaled: time jump detected (slept 20m23s), probably wake from sleep
20:10:23  kernel: PM: hibernation: hibernation exit
20:10:23  systemd-logind: Lid opened.
```

No `Couldn't hibernate`, same boot id, swap back to `0 B`.

The three failures, each hidden behind the previous one:

| Failure | Evidence | Fix |
|---|---|---|
| `platform` S4 entry | `ACPI: PM: Waking up from system sleep state S4`, no image written | `HibernateMode=shutdown` |
| `iptsd` spinning after a resume | `Freezing user space processes failed after 20.006 seconds … task:iptsd state:R` | hold it off for the whole transition, not just before the suspend |
| the hold flag leaking | `/run/iptsd-hold` left behind → touchscreen mute until removed by hand | release out-of-band with `systemd-run`; `iptsd-hold-expire.timer` as a five-minute backstop |

The insight worth keeping: **stopping `iptsd` before the suspend protects nothing.** The IPTS
device re-enumerates on resume and `50-iptsd.rules` starts the daemon again about a second before
the hibernate step — by then it is wedged in `hidraw_ioctl → ipts_control_start → MEI` and can no
longer be stopped. The udev hold rule is what actually makes the freeze possible.

Repeated cycles: proven the same evening. A second hibernate in the same boot ran at 21:07 and
stayed off for **12 hours** — `tailscaled: time jump detected (slept 12h32m50s)`, `PM: hibernation:
hibernation exit` at 09:10 next morning, same boot id, swap back to `0 B`.

That also corrects an earlier misreading in this chapter: the `Hibernation image restored
successfully` branch that made hibernation look like a once-per-boot trick only appeared when
`iptsd` was still running during the transition. It is iptsd interference, not a kernel limit.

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

1. Lid close is `suspend-then-hibernate` with a 30-minute delay: `s2idle` first, then off. Cheap
   to resume if you come back quickly, zero drain if you don't.
2. `iptsd` is stopped for the transition, so touch is unavailable for the few seconds after resume
   until the release job runs.
3. Hibernate writes RAM — keyring, tokens, terminal scrollback — into unencrypted swap. See the
   security note below.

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
